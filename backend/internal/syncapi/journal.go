package syncapi

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"regexp"
	"time"
)

type blobRef struct {
	Blob string `json:"blob"`
	N    int    `json:"n"`
	Drive []string `json:"drive,omitempty"`
}
type journalOp struct {
	Op      string    `json:"op"`
	Key     []byte    `json:"key"`
	Proof   string    `json:"proof"`
	Doc     string    `json:"doc"`
	Version int64     `json:"version"`
	Blob    string    `json:"blob"`
	Seq     int       `json:"seq"`
	Data    []byte    `json:"data"`
	Refs    []blobRef `json:"refs"`
	DriveID string `json:"drive_id,omitempty"`
}
type journalHead struct {
	Doc     string    `json:"doc"`
	Version int64     `json:"version"`
	Refs    []blobRef `json:"refs"`
}

var journalDoc = regexp.MustCompile("^hds-(note|book)-[a-f0-9]{32}$")
var blobID = regexp.MustCompile("^[a-f0-9]{32}$")
var vaultProof = regexp.MustCompile("^[a-f0-9]{64}$")
var driveIDPattern = regexp.MustCompile("^[A-Za-z0-9_-]{1,180}$")
var driveFilePattern = regexp.MustCompile("^[A-Za-z0-9_-]{10,180}$")
const driveGroupSize = 8

func validDriveRef(b blobRef) bool {
 if len(b.Drive)==0 { return true }
 if len(b.Drive)!=(b.N+driveGroupSize-1)/driveGroupSize {return false}
 seen:=map[string]bool{}
 for _, id := range b.Drive {
  if !driveFilePattern.MatchString(id) || seen[id] {return false}
  seen[id]=true
 }
 return true
}


func (q journalOp) valid() bool {
 if q.DriveID != "" && !driveIDPattern.MatchString(q.DriveID) {return false}
 switch q.Op {
 case "drive_status":
  return q.DriveID==""
 case "drive_bind":
  return driveIDPattern.MatchString(q.DriveID)
 case "recover":
		return len(q.Key) == 0 || len(q.Key) == 32
	case "status":
		return true
	case "init":
		return vaultProof.MatchString(q.Proof)
	case "list":
		return q.Doc == "" || journalDoc.MatchString(q.Doc)
	}
	if !journalDoc.MatchString(q.Doc) {
		return false
	}
	switch q.Op {
	case "put", "get":
		return blobID.MatchString(q.Blob) && q.Seq >= 0 && q.Seq < 16384 && (q.Op == "get" || len(q.Data) >= 28 && len(q.Data) <= 524320)
	case "commit":
		if q.Version < 0 || q.Version >= 9007199254740990 || len(q.Refs) == 0 || len(q.Refs) > 4096 {
			return false
		}
		seen := map[string]bool{}
		for _, b := range q.Refs {
			if !blobID.MatchString(b.Blob) || b.N <= 0 || b.N > 16384 || !validDriveRef(b) || seen[b.Blob] {
				return false
			}
			seen[b.Blob] = true
		}
		return true
	}
	return false
}
func journalHandler(db *sql.DB, identity Identity) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		a, ok := identity(w, r)
		if !ok {
			return
		}
		var q journalOp
		dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 768*1024))
		dec.DisallowUnknownFields()
		if dec.Decode(&q) != nil || dec.Decode(new(any)) != io.EOF || !q.valid() {
			reject(w, 400, "invalid_journal_request")
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 12*time.Second)
		defer cancel()
		v, err := journalRequest(ctx, db, a, q)
		switch {
		case errors.Is(err, errConflict):
			reject(w, 409, "journal_changed")
		case errors.Is(err, sql.ErrNoRows):
			reject(w, 404, "journal_missing")
		case err != nil:
			reject(w, 503, "journal_unavailable")
		default:
			respond(w, 200, v)
		}
	}
}
// Binding is immutable in this release: a different Google account cannot
// silently replace the vault. No OAuth tokens or Google files reach HDS.
type driveQuery interface {
 QueryRowContext(context.Context,string,...any)*sql.Row
}
func driveBinding(ctx context.Context,q driveQuery,account string)(string,error){
 var id string
 err:=q.QueryRowContext(ctx,"SELECT drive_id FROM journal_drive_accounts WHERE account_id=$1",account).Scan(&id)
 if errors.Is(err,sql.ErrNoRows){return "",nil}
 return id,err
}
func bindDrive(ctx context.Context,db *sql.DB,a,id string)(any,error){
 tx,err:=db.BeginTx(ctx,nil)
 if err!=nil{return nil,err}
 defer tx.Rollback()
 var locked string
 if err=tx.QueryRowContext(ctx,"SELECT id::text FROM accounts WHERE id=$1 FOR UPDATE",a).Scan(&locked);err!=nil{return nil,err}
 if _,err=tx.ExecContext(ctx,"INSERT INTO journal_drive_accounts(account_id,drive_id) VALUES($1,$2) ON CONFLICT DO NOTHING",a,id);err!=nil{return nil,err}
 current,err:=driveBinding(ctx,tx,a)
 if err!=nil{return nil,err}
 if current!=id{return nil,errConflict}
 return map[string]string{"drive_id":current},tx.Commit()
}

func journalRequest(ctx context.Context, db *sql.DB, a string, q journalOp) (any, error) {
 switch q.Op {
 case "drive_status":
  id,err:=driveBinding(ctx,db,a)
  return map[string]string{"drive_id":id},err
 case "drive_bind":
  return bindDrive(ctx,db,a,q.DriveID)

	case "recover":
		return recoverJournal(ctx, db, a, q.Key)
	case "init", "status":
		if q.Op == "init" {
			if _, err := db.ExecContext(ctx, "INSERT INTO journal_vaults(account_id,verifier) VALUES($1,$2) ON CONFLICT DO NOTHING", a, q.Proof); err != nil {
				return nil, err
			}
		}
		var proof string
		err := db.QueryRowContext(ctx, "SELECT verifier FROM journal_vaults WHERE account_id=$1", a).Scan(&proof)
		if errors.Is(err, sql.ErrNoRows) {
			err = nil
		}
		return map[string]string{"proof": proof}, err
	case "list":
  bound,err:=driveBinding(ctx,db,a)
  if err!=nil{return nil,err}
  if bound!=q.DriveID{return nil,errConflict}
  rows, err := db.QueryContext(ctx, "SELECT doc,version,manifest FROM journal_heads WHERE account_id=$1 AND doc>$2 ORDER BY doc LIMIT 6", a, q.Doc)
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		out := []journalHead{}
		for rows.Next() {
			var h journalHead
			var raw []byte
			if err = rows.Scan(&h.Doc, &h.Version, &raw); err != nil {
				return nil, err
			}
			if err = json.Unmarshal(raw, &h.Refs); err != nil {
				return nil, err
			}
			out = append(out, h)
		}
		return map[string]any{"heads": out}, rows.Err()
	case "get":
  bound,err:=driveBinding(ctx,db,a)
  if err!=nil{return nil,err}
  if bound!=q.DriveID{return nil,errConflict}
  var data []byte
		err = db.QueryRowContext(ctx, "SELECT payload FROM journal_blocks WHERE account_id=$1 AND doc=$2 AND blob=$3 AND seq=$4 AND committed", a, q.Doc, q.Blob, q.Seq).Scan(&data)
		return map[string]any{"data": data}, err
	}
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback()
 // The same account lock serializes Drive activation and old-client writes.
 var accountLock string
 if err=tx.QueryRowContext(ctx,"SELECT id::text FROM accounts WHERE id=$1 FOR UPDATE",a).Scan(&accountLock);err!=nil{return nil,err}
 bound,err:=driveBinding(ctx,tx,a)
 if err!=nil{return nil,err}
 if bound!=q.DriveID || (bound!="" && q.Op=="put"){return nil,errConflict}
 for _,ref:=range q.Refs{
  if (bound!="")!=(len(ref.Drive)>0){return nil,errConflict}
 }
 var ignored string
	if err = tx.QueryRowContext(ctx, "SELECT account_id::text FROM journal_vaults WHERE account_id=$1 FOR UPDATE", a).Scan(&ignored); err != nil {
		return nil, err
	}
	if q.Op == "put" {
		var stored int
		err = tx.QueryRowContext(ctx, "INSERT INTO journal_blocks(account_id,doc,blob,seq,payload) VALUES($1,$2,$3,$4,$5) ON CONFLICT(account_id,doc,blob,seq) DO UPDATE SET staged_at=now() WHERE journal_blocks.payload=excluded.payload RETURNING seq", a, q.Doc, q.Blob, q.Seq, q.Data).Scan(&stored)
		if errors.Is(err, sql.ErrNoRows) {
			return nil, errConflict
		}
		if err != nil {
			return nil, err
		}
		if q.Seq == 0 {
			if _, err = tx.ExecContext(ctx, "DELETE FROM journal_blocks WHERE account_id=$1 AND NOT committed AND staged_at < now()-interval '1 day'", a); err != nil {
				return nil, err
			}
		}
		return map[string]bool{"ok": true}, tx.Commit()
	}
	var version int64
	err = tx.QueryRowContext(ctx, "SELECT version FROM journal_heads WHERE account_id=$1 AND doc=$2", a, q.Doc).Scan(&version)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return nil, err
	}
	if version != q.Version {
		return nil, errConflict
	}
	raw, _ := json.Marshal(q.Refs)
 if bound=="" {
	// Publish only complete contiguous blobs. No partially downloaded notebook is visible.
	var complete bool
	err = tx.QueryRowContext(ctx, `SELECT NOT EXISTS(
 SELECT 1 FROM jsonb_to_recordset($3::jsonb) AS m(blob text,n int)
 LEFT JOIN LATERAL (SELECT count(*) AS cnt,max(seq) AS last_seq FROM journal_blocks WHERE account_id=$1 AND doc=$2 AND blob=m.blob) b ON true
 WHERE b.cnt<>m.n OR b.last_seq<>m.n-1)`, a, q.Doc, string(raw)).Scan(&complete)
	if err != nil {
		return nil, err
	}
	if !complete {
		return nil, errConflict
	}
	_, err = tx.ExecContext(ctx, `DELETE FROM journal_blocks WHERE account_id=$1 AND doc=$2 AND committed AND blob NOT IN (SELECT v->>'blob' FROM jsonb_array_elements($3::jsonb) v)`, a, q.Doc, string(raw))
	if err != nil {
		return nil, err
	}
	_, err = tx.ExecContext(ctx, `UPDATE journal_blocks SET committed=true WHERE account_id=$1 AND doc=$2 AND NOT committed AND blob IN (SELECT v->>'blob' FROM jsonb_array_elements($3::jsonb) v)`, a, q.Doc, string(raw))
	if err != nil {
		return nil, err
	}
 } else {
  // Preserve the last legacy manifest and all its committed blocks. The client
  // verifies Drive uploads by read-back before publishing a new CAS head.
  _,err=tx.ExecContext(ctx,`INSERT INTO journal_drive_legacy_heads(account_id,doc,version,manifest)
    SELECT account_id,doc,version,manifest FROM journal_heads
    WHERE account_id=$1 AND doc=$2 AND NOT EXISTS (
      SELECT 1 FROM jsonb_array_elements(manifest) m WHERE m ? 'drive'
    ) ON CONFLICT DO NOTHING`,a,q.Doc)
  if err!=nil{return nil,err}
 }
	_, err = tx.ExecContext(ctx, `INSERT INTO journal_heads(account_id,doc,version,manifest) VALUES($1,$2,$3,$4::jsonb) ON CONFLICT(account_id,doc) DO UPDATE SET version=excluded.version,manifest=excluded.manifest`, a, q.Doc, version+1, string(raw))
	if err != nil {
		return nil, err
	}
	return map[string]int64{"version": version + 1}, tx.Commit()
}

// Derive exactly the same legacy proof as the Flutter workspace. Never replace
// a legacy vault key or the winning key of a concurrent first connection.
func accountJournalProof(account string, key []byte) string {
	h := sha256.New()
	h.Write([]byte("hds-journal-v1/account_" + hex.EncodeToString([]byte(account)) + "/"))
	h.Write(key)
	return hex.EncodeToString(h.Sum(nil))
}
func recoverJournal(ctx context.Context, db *sql.DB, account string, proposed []byte) (any, error) {
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback()
	if len(proposed) == 32 {
		_, err = tx.ExecContext(ctx, "INSERT INTO journal_vaults(account_id,verifier,account_key) VALUES($1,$2,$3) ON CONFLICT DO NOTHING", account, accountJournalProof(account, proposed), proposed)
		if err != nil {
			return nil, err
		}
	}
	var proof string
	var key []byte
	err = tx.QueryRowContext(ctx, "SELECT verifier,account_key FROM journal_vaults WHERE account_id=$1 FOR UPDATE", account).Scan(&proof, &key)
	if errors.Is(err, sql.ErrNoRows) {
		return map[string]any{"proof": "", "key": nil}, nil
	}
	if err != nil {
		return nil, err
	}
	if len(key) == 0 && len(proposed) == 32 && subtle.ConstantTimeCompare([]byte(proof), []byte(accountJournalProof(account, proposed))) == 1 {
		if _, err = tx.ExecContext(ctx, "UPDATE journal_vaults SET account_key=$2 WHERE account_id=$1", account, proposed); err != nil {
			return nil, err
		}
		key = proposed
	}
	if len(key) > 0 && subtle.ConstantTimeCompare([]byte(proof), []byte(accountJournalProof(account, key))) != 1 {
		return nil, errors.New("journal recovery integrity check failed")
	}
	return map[string]any{"proof": proof, "key": key}, tx.Commit()
}
