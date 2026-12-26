package auth

import (
	"testing"
	"time"
)

func TestBetaLimitsSeparateKeys(t *testing.T) {
	var l requestLimits
	if !l.allow("a", 1, time.Minute) || l.allow("a", 1, time.Minute) || !l.allow("b", 1, time.Minute) {
		t.Fatal("limit isolation failed")
	}
}
