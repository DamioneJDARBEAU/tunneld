package main

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

// accent is dark enough for white button text (WCAG AA) and is used wherever
// upstream uses its orange.
const accent = "0A8567"

var shades = strings.NewReplacer(
	"fff6ed", "ebfbf6", "feecd6", "d2f6ea", "ffdfb8", "b4efdb", "ffd4a6", "9ae9d0", "fab677", "4fd3ae",
	"f68330", accent, "f46d1b", "09785d", "e55311", "086a52", "be3e10", "075643", "973215", "064536",
	"7a2b14", "05382c", "421308", "03211a", "f58431", accent,
)

var hexColour = regexp.MustCompile(`#[0-9a-fA-F]{6,8}\b`)

func recolour(src []byte) []byte {
	return hexColour.ReplaceAllFunc(src, func(m []byte) []byte {
		low := strings.ToLower(string(m))
		if out := shades.Replace(low); out != low {
			return []byte(out)
		}
		return m
	})
}

// applyOverlay copies our images over upstream's. Every target must exist.
func applyOverlay(root, overlay string) error {
	return walk(overlay, ".", func(path, rel string) error {
		dst := filepath.Join(root, rel)
		if _, err := os.Stat(dst); err != nil {
			return fmt.Errorf("upstream no longer has %s, release stopped", rel)
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		return os.WriteFile(dst, data, 0o644)
	})
}

// checkImages stops the build when upstream adds a logo we have not replaced.
func checkImages(root, overlay string) error {
	for _, dir := range []string{"client/ui/assets", "client/ui/frontend/src/assets/img", "client/ui/frontend/src/assets/logos"} {
		if err := checkImageFolder(root, dir, overlay); err != nil {
			return err
		}
	}
	return nil
}

func checkImageFolder(root, dir, overlay string) error {
	return walk(root, dir, func(_, rel string) error {
		name := filepath.Base(rel)
		ext := filepath.Ext(name)
		if (ext != ".png" && (ext != ".svg" || strings.HasPrefix(rel, "client/ui/assets/"))) || strings.Contains(name, "menu-dot") {
			return nil
		}
		if _, err := os.Stat(filepath.Join(overlay, rel)); err != nil {
			return fmt.Errorf("upstream added %s, draw our version first", rel)
		}
		return nil
	})
}

var resourceText = regexp.MustCompile(`>[^<>]+<|<!\[CDATA\[[\s\S]*?\]\]>`)

func rewriteResources(src []byte, b Brand) []byte {
	return resourceText.ReplaceAllFunc(src, func(m []byte) []byte { return []byte(rewriteText(string(m), b)) })
}

// rewriteFrontendAndNames handles Java, where lower case names are identifiers.
func rewriteFrontendAndNames(src []byte, b Brand) []byte {
	return frontendText.ReplaceAllFunc(src, func(m []byte) []byte {
		s := addresses(string(m), b)
		if strings.Contains(s, "NetBird-") || strings.Contains(s, "NetBird/") {
			return []byte(s)
		}
		return []byte(strings.ReplaceAll(s, "NetBird", b.Name))
	})
}

func rebrandAndroid(root string, b Brand, overlay string) error {
	if err := applyOverlay(root, overlay); err != nil {
		return err
	}
	credit := regexp.MustCompile(`(<string name="about_rights"[^>]*>)[^<]*(<)`)
	for _, dir := range []string{"app/src/main", "tool/src/main"} {
		err := walk(root, dir, func(path, rel string) error {
			return edit(path, func(src []byte) ([]byte, error) {
				switch {
				case strings.HasSuffix(rel, ".java"), strings.HasSuffix(rel, ".kt"):
					return rewriteFrontendAndNames(src, b), nil
				case isWording(rel):
					src = credit.ReplaceAll(src, []byte("${1}"+b.Name+" is based on NetBird, © NetBird GmbH. Free software under the GNU GPL 3.0.${2}"))
					return recolour(rewriteResourcesExceptCredit(src, b)), nil
				case strings.HasSuffix(rel, ".xml"):
					return recolour(src), nil
				}
				return src, nil
			})
		})
		if err != nil {
			return err
		}
	}
	// the tunnel's control socket lives in the app's own folder, so it follows the app id
	lib := filepath.Join(root, "build-android-lib.sh")
	err := edit(lib, func(src []byte) ([]byte, error) {
		return []byte(strings.ReplaceAll(string(src), "/data/data/io.netbird.client/", "/data/data/"+b.BundleID+"/")), nil
	})
	if err != nil {
		return err
	}
	return checkAnchors(root, []Anchor{
		{"build-android-lib.sh", "/data/data/" + b.BundleID + "/"},
		{"app/src/main/res/values/strings.xml", ">" + b.Name + "</string>"},
		{"app/src/main/res/values/colors.xml", "#" + accent},
		{"app/src/main/java/io/netbird/client/ui/server/ManagementUrl.java", b.ManagementURL},
		{"app/build.gradle.kts", "NETBIRD_APPLICATION_ID"},
	})
}

// isWording picks the files people read. Themes and styles sit beside them and
// refer to each other by name, so those names must stay.
func isWording(rel string) bool {
	return strings.Contains(rel, "/res/values") && strings.HasPrefix(filepath.Base(rel), "strings") && strings.HasSuffix(rel, ".xml")
}

var creditLine = regexp.MustCompile(`<string name="about_rights"[^>]*>[^<]*</string>`)

func rewriteResourcesExceptCredit(src []byte, b Brand) []byte {
	keep := creditLine.Find(src)
	out := rewriteResources(src, b)
	if keep != nil {
		out = creditLine.ReplaceAllLiteral(out, keep)
	}
	return out
}

// rebrandLook covers colours, images and the credit line in the desktop app.
func rebrandLook(root string, b Brand, overlay string) error {
	if err := applyOverlay(root, overlay); err != nil {
		return err
	}
	if err := checkImages(root, overlay); err != nil {
		return err
	}
	err := walk(root, "client/ui/frontend/src", func(path, rel string) error {
		if ext := filepath.Ext(rel); ext != ".css" && ext != ".tsx" && ext != ".ts" {
			return nil
		}
		return edit(path, func(src []byte) ([]byte, error) { return recolour(src), nil })
	})
	if err != nil {
		return err
	}
	credit := regexp.MustCompile(`("settings\.about\.copyright":\s*\{\s*"message":\s*")[^"]*(")`)
	return walk(root, "client/ui/i18n/locales", func(path, rel string) error {
		if !strings.HasSuffix(rel, "/common.json") {
			return nil
		}
		return edit(path, func(src []byte) ([]byte, error) {
			return credit.ReplaceAll(src, []byte("${1}"+b.Name+". Based on NetBird, © {year} NetBird GmbH.${2}")), nil
		})
	})
}
