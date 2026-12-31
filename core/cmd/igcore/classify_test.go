package main

import (
	"errors"
	"fmt"
	"testing"

	"go.mau.fi/mautrix-meta/pkg/messagix/httpclient"
	"go.mau.fi/mautrix-meta/pkg/messagix/types"
)

// The app's words for a failure go by `reason` (InstagramLogin.message): an account Instagram refuses (1357031, as the
// library wraps it) isn't signed out, so it's no BAD_CREDENTIALS.
func TestClassify(t *testing.T) {
	answer := func(code int) error {
		return fmt.Errorf("failed to get mailbox: %w", (&types.ErrorResponse{ErrorCode: code, ErrorDescription: "x"}).AsError())
	}
	for _, c := range []struct {
		err           error
		state, reason string
	}{
		{answer(1357031), "UNKNOWN_ERROR", "refused"},
		{answer(1357004), "UNKNOWN_ERROR", ""},
		{errors.New("other"), "UNKNOWN_ERROR", ""},
		{fmt.Errorf("x: %w", httpclient.ErrCheckpointRequired), "BAD_CREDENTIALS", "checkpoint"},
	} {
		if state, reason := classify(c.err); state != c.state || reason != c.reason {
			t.Errorf("%v: %s %q, want %s %q", c.err, state, reason, c.state, c.reason)
		}
	}
}
