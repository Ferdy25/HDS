package auth

import (
	"regexp"
	"strings"
)

var registrationLocal = regexp.MustCompile("^[a-z0-9!#$%&'*+/=?^_`{|}~.-]+$")
var registrationLabel = regexp.MustCompile(`^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$`)
var registrationTLD = regexp.MustCompile(`^[a-z]{2,63}$`)
var gmailLocal = regexp.MustCompile(`^[a-z0-9.]+$`)

// This checks format only, not mailbox ownership.
func registrationEmail(raw string) (string, bool) {
	email, ok := normalizeEmail(raw)
	if !ok {
		return "", false
	}
	local, domain, _ := strings.Cut(email, "@")
	if len(local) == 0 || len(local) > 64 || !registrationLocal.MatchString(local) ||
		strings.HasPrefix(local, ".") || strings.HasSuffix(local, ".") || strings.Contains(local, "..") {
		return "", false
	}
	labels := strings.Split(domain, ".")
	if len(labels) < 2 || !registrationTLD.MatchString(labels[len(labels)-1]) {
		return "", false
	}
	for _, label := range labels {
		if !registrationLabel.MatchString(label) {
			return "", false
		}
	}
	if (domain == "gmail.com" || domain == "googlemail.com") && !gmailLocal.MatchString(local) {
		return "", false
	}
	return email, true
}

// Use only for new-registration duplicate checks. Existing account IDs and
// login emails are deliberately unchanged until ownership verification exists.
func gmailRegistrationKey(email string) string {
	local, domain, ok := strings.Cut(strings.ToLower(email), "@")
	if !ok || (domain != "gmail.com" && domain != "googlemail.com") {
		return ""
	}
	local, _, _ = strings.Cut(local, "+")
	return strings.ReplaceAll(local, ".", "") + "@gmail.com"
}
