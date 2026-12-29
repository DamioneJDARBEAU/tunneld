package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

var brand = Brand{
	Name: "tunnelD", Command: "tunneld", Publisher: "tunnelD", BundleID: "dev.example.tunneld",
	Interface: "td0", ManagementURL: "https://hub.example.dev:443", Website: "https://example.dev",
	Downloads: "https://get.example.dev", Docs: "https://example.dev/manual", Source: "https://github.com/me/tunneld",
}

func goSource(t *testing.T, src string) string {
	t.Helper()
	out, err := rewriteGo("x.go", []byte(src), brand)
	if err != nil {
		t.Fatal(err)
	}
	return string(out)
}

func TestVisibleTextIsRebranded(t *testing.T) {
	cases := map[string]string{
		`"Connect to the NetBird network"`:            `"Connect to the tunnelD network"`,
		`"run 'netbird up' first"`:                    `"run 'tunneld up' first"`,
		`"/etc/netbird/"`:                             `"/etc/tunneld/"`,
		`"unix:///var/run/netbird.sock"`:              `"unix:///var/run/tunneld.sock"`,
		`"\\Netbird\\"`:                               `"\\tunnelD\\"`,
		`"netbird-ui.exe"`:                            `"tunneld-ui.exe"`,
		`"wt0"`:                                       `"td0"`,
		`"https://api.netbird.io:443"`:                `"https://hub.example.dev:443"`,
		`"https://api.netbird.io"`:                    `"https://hub.example.dev"`,
		`"https://pkgs.netbird.io/windows/x64"`:       `"https://get.example.dev/windows/x64"`,
		`"https://docs.netbird.io/how-to/setup-keys"`: `"https://example.dev/manual"`,
	}
	for in, want := range cases {
		got := goSource(t, "package p\n\nvar s = "+in+"\n")
		if !strings.Contains(got, want) {
			t.Errorf("%s became %s, want %s", in, got, want)
		}
	}
}

func TestReleaseDownloadsPointAtOwnServer(t *testing.T) {
	got := goSource(t, "package p\n\nvar s = \"https://github.com/netbirdio/netbird/releases/download/v%version/netbird_installer_%version_windows_%arch.exe\"\n")
	want := `"https://get.example.dev/releases/v%version/tunneld_installer_%version_windows_%arch.exe"`
	if !strings.Contains(got, want) {
		t.Errorf("got %s", got)
	}
}

func TestProtocolStringsNeverChange(t *testing.T) {
	for _, s := range []string{
		`"NetBird-SSH-Server"`, `"NetBird-SSH-Proxy"`, `"NetBird-JWT-Required"`, `"netbird-jwt"`,
		`"NetBird/VNC/Noise/v1\x00"`, `"netbird-vnc-daemon"`, `"netbird.selfhosted"`, `"a.netbird.cloud"`,
		`"refused@netbird.io"`, `"netbirdIpv6: fd00::1"`, `"netbird:status"`, `"netbird-desktop-ui/"`, `"netbird-rt-fwd"`,
	} {
		if got := goSource(t, "package p\n\nvar s = "+s+"\n"); !strings.Contains(got, s) {
			t.Errorf("protocol string %s was changed: %s", s, got)
		}
	}
}

func TestImportsTagsIdentifiersAndCommentsAreLeftAlone(t *testing.T) {
	src := "package p\n\nimport \"github.com/netbirdio/netbird/version\"\n\n" +
		"// NetBird comment\ntype T struct {\n\tNetbirdIP string `json:\"netbirdIp\"`\n}\n\nvar v = version.NetbirdVersion()\n"
	if got := goSource(t, src); got != src {
		t.Errorf("source changed:\n%s", got)
	}
}

func TestRewriteIsRepeatable(t *testing.T) {
	once := goSource(t, "package p\n\nvar s = \"NetBird at /etc/netbird/ on wt0\"\n")
	if twice := goSource(t, once); twice != once {
		t.Errorf("second run changed output: %s", twice)
	}
}

func TestMissingAnchorStopsTheBuild(t *testing.T) {
	root := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "a.go"), []byte("package p\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	err := checkAnchors(root, []Anchor{{File: "a.go", Text: "td0"}})
	if err == nil {
		t.Fatal("a missing anchor must fail so a changed upstream is never shipped half-branded")
	}
}

func TestLeakScanFindsOldAddresses(t *testing.T) {
	root := t.TempDir()
	os.MkdirAll(filepath.Join(root, "client"), 0o755)
	os.WriteFile(filepath.Join(root, "client", "a.go"), []byte("package p\n\nvar s = \"https://pkgs.netbird.io/x\"\n"), 0o644)
	leaks, err := findLeaks(root)
	if err != nil {
		t.Fatal(err)
	}
	if len(leaks) != 1 {
		t.Fatalf("want 1 leak, got %v", leaks)
	}
}

func TestTelemetryAndDebugUploadsLeaveTheOriginalVendor(t *testing.T) {
	for _, s := range []string{`"https://ingest.netbird.io/config"`, `"https://upload.debug.netbird.io/upload-url"`} {
		got := goSource(t, "package p\n\nvar s = "+s+"\n")
		if strings.Contains(got, "netbird.io") {
			t.Errorf("%s still reaches the original vendor: %s", s, got)
		}
	}
}

func TestTranslationKeysSurvive(t *testing.T) {
	in := `"common.netbird": { "message": "Open NetBird", "description": "x" }`
	got := string(rewriteLocale([]byte(in), brand))
	if got != `"common.netbird": { "message": "Open tunnelD", "description": "x" }` {
		t.Errorf("got %s", got)
	}
}

func TestConsoleBannerStaysAWorkingFunction(t *testing.T) {
	out, err := replaceBanner([]byte("const ART = `a`;\nexport function welcome() {\n const m = `NetBird`;\n}\n"), brand)
	if err != nil {
		t.Fatal(err)
	}
	if got := string(out); !strings.Contains(got, "export function welcome() {") || strings.Contains(got, "NetBird") {
		t.Errorf("got %s", got)
	}
	if _, err := replaceBanner([]byte("export const x = 1"), brand); err == nil {
		t.Error("a missing welcome() must stop the build")
	}
}

func TestUpdateKeyMustBeOurs(t *testing.T) {
	root := t.TempDir()
	dst := filepath.Join(root, rootKeyFile)
	os.MkdirAll(filepath.Dir(dst), 0o755)
	os.WriteFile(dst, []byte("-----BEGIN ROOT PUBLIC KEY-----\nvendor\n"), 0o644)
	write := func(body string) string {
		p := filepath.Join(t.TempDir(), "key.pem")
		os.WriteFile(p, []byte(body), 0o600)
		return p
	}
	if err := installRootKey(root, write("-----BEGIN ROOT PUBLIC KEY-----\nvendor\n")); err == nil {
		t.Error("the vendor key must be refused")
	}
	if err := installRootKey(root, write("-----BEGIN ROOT PRIVATE KEY-----\nours\n")); err == nil {
		t.Error("a private key must never be embedded")
	}
	if err := installRootKey(root, write("-----BEGIN ROOT PUBLIC KEY-----\nours\n")); err != nil {
		t.Error(err)
	}
	if got, _ := os.ReadFile(dst); !strings.Contains(string(got), "ours") {
		t.Error("our key was not installed")
	}
}

func TestAccentColoursAreReplaced(t *testing.T) {
	got := string(recolour([]byte("--color-netbird-400: #f68330; #F46D1B #89F58431 #26f58431 #ffffff")))
	if strings.Contains(strings.ToLower(got), "f68330") || strings.Contains(strings.ToLower(got), "f58431") || strings.Contains(strings.ToLower(got), "f46d1b") {
		t.Errorf("old accent remains: %s", got)
	}
	if !strings.Contains(got, "#89"+accent) || !strings.Contains(got, "#ffffff") {
		t.Errorf("transparency or other colours damaged: %s", got)
	}
}

func TestAndroidStringsKeepTheirNames(t *testing.T) {
	in := `<string name="peer_detail_netbird_ip">NetBird IP</string><string name="u">https://netbird.selfhosted.com:443</string>`
	want := `<string name="peer_detail_netbird_ip">tunnelD IP</string><string name="u">https://hub.example.dev:443</string>`
	if got := string(rewriteResources([]byte(in), brand)); got != want {
		t.Errorf("got %s", got)
	}
}

func TestAndroidCodeKeepsMarkersAndClassNames(t *testing.T) {
	in := `a("io.netbird.client.MainActivity"); b("netbird-ssh-password-required"); c("https://api.netbird.io:443"); d("NetBird is not running"); // NetBird`
	want := `a("io.netbird.client.MainActivity"); b("netbird-ssh-password-required"); c("https://hub.example.dev:443"); d("tunnelD is not running"); // NetBird`
	if got := string(rewriteFrontendAndNames([]byte(in), brand)); got != want {
		t.Errorf("got %s", got)
	}
}

func TestOverlayRefusesFilesUpstreamNoLongerHas(t *testing.T) {
	root, over := t.TempDir(), t.TempDir()
	os.WriteFile(filepath.Join(over, "icon.png"), []byte("ours"), 0o644)
	if err := applyOverlay(root, over); err == nil {
		t.Fatal("a moved upstream image must stop the build, or the old logo would ship")
	}
	os.WriteFile(filepath.Join(root, "icon.png"), []byte("theirs"), 0o644)
	if err := applyOverlay(root, over); err != nil {
		t.Fatal(err)
	}
	if got, _ := os.ReadFile(filepath.Join(root, "icon.png")); string(got) != "ours" {
		t.Error("image not replaced")
	}
}

func TestOnlyWordingFilesAreTranslated(t *testing.T) {
	for rel, want := range map[string]bool{
		"app/src/main/res/values/strings.xml": true, "app/src/main/res/values-de/strings.xml": true,
		"app/src/main/res/values/themes.xml": false, "app/src/main/res/values/colors.xml": false,
	} {
		if isWording(rel) != want {
			t.Errorf("%s: want %v", rel, want)
		}
	}
}

func TestNewUpstreamPictureStopsTheBuild(t *testing.T) {
	root, over := t.TempDir(), t.TempDir()
	for _, d := range []string{"client/ui/assets", "client/ui/frontend/src/assets/img", "client/ui/frontend/src/assets/logos"} {
		os.MkdirAll(filepath.Join(root, d), 0o755)
	}
	if err := checkImages(root, over); err != nil {
		t.Fatal(err)
	}
	os.WriteFile(filepath.Join(root, "client/ui/frontend/src/assets/img/welcome.png"), nil, 0o644)
	if err := checkImages(root, over); err == nil {
		t.Error("a picture we have not redrawn must stop the build")
	}
}
