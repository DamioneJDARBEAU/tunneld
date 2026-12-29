// Copied into client/internal/updater/reposign by tests/tamper.sh, so the
// attack runs against the same verifier the apps use.
package reposign

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestTampering(t *testing.T) {
	release, version, name := os.Getenv("TD_RELEASE"), os.Getenv("TD_VERSION"), os.Getenv("TD_FILE")
	forged := os.Getenv("TD_FORGED")
	ours := httptest.NewServer(http.FileServer(http.Dir(filepath.Join(release, "signatures"))))
	defer ours.Close()
	attacker := httptest.NewServer(http.FileServer(http.Dir(filepath.Join(forged, "signatures"))))
	defer attacker.Close()

	good, err := os.ReadFile(filepath.Join(release, "releases", "v"+version, name))
	if err != nil {
		t.Fatal(err)
	}
	check := func(url string, body []byte) error {
		v, err := NewArtifactVerify(url)
		if err != nil {
			t.Fatal(err)
		}
		p := filepath.Join(t.TempDir(), name)
		if err := os.WriteFile(p, body, 0o600); err != nil {
			t.Fatal(err)
		}
		return v.Verify(context.Background(), version, p)
	}
	if err := check(ours.URL, good); err != nil {
		t.Fatalf("a genuine update was refused: %v", err)
	}
	bad := append([]byte(nil), good...)
	bad[len(bad)/2] ^= 1
	if err := check(ours.URL, bad); err == nil {
		t.Fatal("an update with one changed bit was accepted")
	}
	if err := check(attacker.URL, good); err == nil {
		t.Fatal("an update signed by someone else's keys was accepted")
	} else if !strings.Contains(err.Error(), "revocation") && !strings.Contains(err.Error(), "key") {
		t.Fatalf("refused for an unexpected reason: %v", err)
	}
}
