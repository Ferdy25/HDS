package auth

import "testing"

func TestRegistrationEmail(t *testing.T) {
	for _, email := range []string{
		"example@gmail. com", "example@gmail", "example++@gmail.com",
		"a..b@gmail.com", "a@-example.com", "a@b.c", "a@@example.com",
	} {
		if _, ok := registrationEmail(email); ok {
			t.Errorf("accepted invalid registration address: %q", email)
		}
	}
	for _, email := range []string{"example@gmail.com", "ex.ample@gmail.com", "a+tag@example.com", "user@example.invalid"} {
		if _, ok := registrationEmail(email); !ok {
			t.Errorf("rejected supported format: %q", email)
		}
	}
	for _, email := range []string{"example@gmail.com", "ex.ample@gmail.com", "example+tag@googlemail.com"} {
		if got := gmailRegistrationKey(email); got != "example@gmail.com" {
			t.Errorf("wrong Gmail key: %q", got)
		}
	}
	if gmailRegistrationKey("a.b@example.com") != "" {
		t.Fatal("non-Gmail domain must not be normalized")
	}
}
