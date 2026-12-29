// Command rebrand turns an upstream source tree into tunnelD. It fails, and so
// stops an automatic release, whenever upstream has moved something it relies on.
package main

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

// Anchor is text that must exist after rebranding.
type Anchor struct {
	File string
	Text string
}

var goRoots = []string{"client", "version", "upload-server"}

// Protocol, firewall and platform code that must stay identical to upstream.
var untouched = []string{
	"client/firewall/", "client/system/", "client/wasm/", "client/anonymize/",
	"client/ios/", "client/proto/", "client/testutil/",
}

var textFiles = []string{
	"client/installer.nsis", "client/manifest.xml", "client/netbird.wxs",
	"client/ui/build/config.yml", "client/ui/build/windows/info.json",
	"client/ui/build/windows/wails.exe.manifest",
	"client/ui/build/darwin/Info.plist", "client/ui/build/linux/netbird-ui.desktop",
	"client/ui/build/linux/polkit/io.netbird.settings.policy",
	"client/ui/frontend/index.html",
	"release_files/post_install.sh", "release_files/pre_remove.sh",
	"release_files/ui-post-install.sh", "release_files/darwin-ui-installer.sh",
	"release_files/darwin-ui-uninstaller.sh",
	"release_files/darwin_pkg/preinstall", "release_files/darwin_pkg/postinstall",
}

var frontendText = regexp.MustCompile("\"[^\"\\n]*\"|`[^`]*`")

var oldAddress = regexp.MustCompile(`https?://[\w.-]*netbird\.io|github\.com/netbirdio/netbird/releases`)

func isUntouched(rel string) bool {
	for _, p := range untouched {
		if strings.HasPrefix(rel, p) {
			return true
		}
	}
	return false
}

func edit(path string, change func([]byte) ([]byte, error)) error {
	src, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	out, err := change(src)
	if err != nil {
		return fmt.Errorf("%s: %w", path, err)
	}
	if string(out) == string(src) {
		return nil
	}
	info, err := os.Stat(path)
	if err != nil {
		return err
	}
	return os.WriteFile(path, out, info.Mode())
}

func walk(root, dir string, visit func(path, rel string) error) error {
	return filepath.WalkDir(filepath.Join(root, dir), func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			if d.Name() == "node_modules" || d.Name() == "bindings" {
				return filepath.SkipDir
			}
			return nil
		}
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		return visit(path, filepath.ToSlash(rel))
	})
}

func rebrand(root string, b Brand) error {
	for _, dir := range goRoots {
		err := walk(root, dir, func(path, rel string) error {
			if !strings.HasSuffix(rel, ".go") || strings.HasSuffix(rel, ".pb.go") || isUntouched(rel) {
				return nil
			}
			return edit(path, func(src []byte) ([]byte, error) { return rewriteGo(rel, src, b) })
		})
		if err != nil {
			return err
		}
	}
	err := walk(root, "client/ui", func(path, rel string) error {
		switch {
		case strings.HasPrefix(rel, "client/ui/i18n/locales/") && strings.HasSuffix(rel, "/common.json"):
			return edit(path, func(src []byte) ([]byte, error) { return rewriteLocale(src, b), nil })
		case strings.HasPrefix(rel, "client/ui/frontend/src/") && (strings.HasSuffix(rel, ".tsx") || strings.HasSuffix(rel, ".ts")):
			return edit(path, func(src []byte) ([]byte, error) { return rewriteFrontend(src, b), nil })
		}
		return nil
	})
	if err != nil {
		return err
	}
	banner := "client/ui/frontend/src/lib/welcome.ts"
	if err := edit(filepath.Join(root, banner), func(src []byte) ([]byte, error) { return replaceBanner(src, b) }); err != nil {
		return err
	}
	for _, f := range textFiles {
		err := edit(filepath.Join(root, f), func(src []byte) ([]byte, error) {
			return []byte(rewriteText(string(src), b)), nil
		})
		if err != nil {
			return err
		}
	}
	return nil
}

// replaceBanner swaps the vendor advert in the developer console for one line.
func replaceBanner(src []byte, b Brand) ([]byte, error) {
	if !strings.Contains(string(src), "export function welcome()") {
		return nil, fmt.Errorf("welcome() not found")
	}
	line := fmt.Sprintf("%s %s", b.Name, b.Website)
	return []byte("export function welcome() {\n    // eslint-disable-next-line no-console\n    console.log(" + strconv.Quote(line) + ");\n}\n"), nil
}

// rewriteFrontend limits changes to addresses and the product name inside
// quotes. Class names, translation keys and event names use lower case.
func rewriteFrontend(src []byte, b Brand) []byte {
	return frontendText.ReplaceAllFunc(src, func(m []byte) []byte {
		s := addresses(string(m), b)
		s = strings.ReplaceAll(s, `"https://github.com/netbirdio/netbird"`, `"`+b.Source+`"`)
		return []byte(strings.ReplaceAll(s, `"NetBird"`, `"`+b.Name+`"`))
	})
}

func checkAnchors(root string, anchors []Anchor) error {
	var missing []string
	for _, a := range anchors {
		src, err := os.ReadFile(filepath.Join(root, a.File))
		if err != nil || !strings.Contains(string(src), a.Text) {
			missing = append(missing, fmt.Sprintf("%s needs %q", a.File, a.Text))
		}
	}
	if missing != nil {
		return fmt.Errorf("upstream changed, release stopped:\n  %s", strings.Join(missing, "\n  "))
	}
	return nil
}

// findLeaks lists code that still contacts the original vendor.
func findLeaks(root string) ([]string, error) {
	var leaks []string
	for _, dir := range goRoots {
		if _, err := os.Stat(filepath.Join(root, dir)); os.IsNotExist(err) {
			continue
		}
		err := walk(root, dir, func(path, rel string) error {
			ext := filepath.Ext(rel)
			if (ext != ".go" && ext != ".ts" && ext != ".tsx") || strings.HasSuffix(rel, "_test.go") || strings.HasPrefix(rel, "client/internal/metrics/infra/") {
				return nil
			}
			src, err := os.ReadFile(path)
			if err != nil {
				return err
			}
			for i, line := range strings.Split(string(src), "\n") {
				if strings.HasPrefix(strings.TrimSpace(line), "//") {
					continue
				}
				if m := oldAddress.FindString(line); m != "" {
					leaks = append(leaks, fmt.Sprintf("%s:%d %s", rel, i+1, m))
				}
			}
			return nil
		})
		if err != nil {
			return nil, err
		}
	}
	return leaks, nil
}

func anchorsFor(b Brand) []Anchor {
	return []Anchor{
		{"client/iface/configurer/name.go", `"` + b.Interface + `"`},
		{"client/internal/profilemanager/config.go", b.ManagementURL},
		{"client/internal/updater/installer/repourl_prod.go", b.Downloads + "/signatures"},
		{"client/internal/updater/installer/installer_run_windows.go", b.Downloads + "/releases/v%version/" + b.Command + "_installer_"},
		{"client/internal/updater/installer/installer_run_windows.go", `"` + b.Command + `.exe"`},
		{"client/internal/updater/installer/installer_run_darwin.go", b.Downloads + "/releases/v%version/"},
		{"client/internal/metrics/push.go", b.Downloads + "/disabled"},
		{"client/cmd/root.go", `"unix:///var/run/` + b.Command + `.sock"`},
		{"client/installer.nsis", `!define APP_NAME "` + b.Name + `"`},
		{"version/update.go", b.Downloads + "/releases/latest/version"},
	}
}

const rootKeyFile = "client/internal/updater/reposign/certs/root-pub.pem"

// installRootKey makes the apps trust our update key in place of the vendor's.
func installRootKey(root, keyFile string) error {
	key, err := os.ReadFile(keyFile)
	if err != nil {
		return fmt.Errorf("update signing key: %w", err)
	}
	dst := filepath.Join(root, rootKeyFile)
	old, err := os.ReadFile(dst)
	if err != nil {
		return fmt.Errorf("upstream moved its update key: %w", err)
	}
	if !strings.Contains(string(key), "PUBLIC KEY") || strings.Contains(string(key), "PRIVATE") {
		return fmt.Errorf("%s is not a public key", keyFile)
	}
	if string(key) == string(old) {
		return fmt.Errorf("refusing to ship the original vendor's update key")
	}
	return os.WriteFile(dst, key, 0o644)
}

func run(root, brandFile, keyFile string) error {
	overlays := filepath.Join(filepath.Dir(brandFile), "brand", "overlay")
	raw, err := os.ReadFile(brandFile)
	if err != nil {
		return err
	}
	var b Brand
	if err := json.Unmarshal(raw, &b); err != nil {
		return err
	}
	if keyFile == "android" {
		return rebrandAndroid(root, b, filepath.Join(overlays, "android"))
	}
	if err := rebrand(root, b); err != nil {
		return err
	}
	if err := rebrandLook(root, b, filepath.Join(overlays, "desktop")); err != nil {
		return err
	}
	if err := installRootKey(root, keyFile); err != nil {
		return err
	}
	if err := checkAnchors(root, anchorsFor(b)); err != nil {
		return err
	}
	leaks, err := findLeaks(root)
	if err != nil {
		return err
	}
	if leaks != nil {
		return fmt.Errorf("old addresses remain, release stopped:\n  %s", strings.Join(leaks, "\n  "))
	}
	return nil
}

func main() {
	if len(os.Args) != 4 {
		fmt.Fprintln(os.Stderr, "usage: rebrand <upstream source folder> <brand.json> <root-pub.pem, or the word android>")
		os.Exit(2)
	}
	if err := run(os.Args[1], os.Args[2], os.Args[3]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	fmt.Println("rebrand complete")
}
