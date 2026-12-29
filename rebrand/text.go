package main

import (
	"bytes"
	"go/ast"
	"go/parser"
	"go/token"
	"regexp"
	"strings"
)

// Brand holds the values from brand.json.
type Brand struct {
	Name          string `json:"name"`
	Command       string `json:"command"`
	Publisher     string `json:"publisher"`
	BundleID      string `json:"bundleId"`
	Interface     string `json:"interface"`
	ManagementURL string `json:"managementURL"`
	Website       string `json:"website"`
	Downloads     string `json:"downloads"`
	Docs          string `json:"docs"`
	Source        string `json:"source"`
	Description   string `json:"description"`
}

// protected matches text that peers, the server or other processes compare
// byte for byte. Changing any of it breaks connections.
var protected = regexp.MustCompile(strings.Join([]string{
	`NetBird-(?:SSH|JWT)[\w-]*`,
	`NetBird/VNC[\w/]*`,
	`netbird-vnc[\w-]*`,
	`netbird-(?:no-)?jwt`,
	`netbird-desktop-ui/`,
	`netbird-kubeapi-proxy`,
	`netbird-ssh-(?:password|hostkey)[\w-]*`,
	`netbird-(?:rt|nat|mangle|acl|fwd|prerouting|ipv6)-[\w%-]+`,
	`netbird:[a-z][\w:-]*`,
	`netbird_requires_flag`,
	`netbirdIp(?:v6)?`,
	`refused@netbird\.io`,
	`[\w.-]*netbird\.(?:cloud|selfhosted|stage)[\w.]*`,
	`(?:https?://)?github\.com/netbirdio/[\w./%-]+`,
	`github\.com/netbirdio`,
}, "|"))

var (
	docsURL    = regexp.MustCompile(`https://(?:docs|forum)\.netbird\.io[\w./#-]*`)
	siteURL    = regexp.MustCompile(`https://(?:www\.)?netbird\.io[\w./#-]*`)
	releaseTag = regexp.MustCompile(`https://github\.com/netbirdio/netbird/releases/(?:latest|tag/v?)`)
	localeText = regexp.MustCompile(`("message":\s*")((?:[^"\\]|\\.)*)(")`)
	oldIface   = regexp.MustCompile(`\bwt0\b`)
)

func addresses(s string, b Brand) string {
	s = strings.NewReplacer(
		"https://github.com/netbirdio/netbird/releases/download/", b.Downloads+"/releases/",
		"https://publickeys.netbird.io/artifact-signatures", b.Downloads+"/signatures",
		"https://pkgs.netbird.io", b.Downloads,
		"https://ingest.netbird.io", b.Downloads+"/disabled",
		"https://upload.debug.netbird.io", b.Downloads+"/disabled",
		"https://app.netbird.io/install", b.Downloads,
		"https://api.netbird.io:443", b.ManagementURL,
		"https://app.netbird.io:443", b.ManagementURL,
		"https://api.netbird.io", strings.TrimSuffix(b.ManagementURL, ":443"),
		"https://app.netbird.io", strings.TrimSuffix(b.ManagementURL, ":443"),
		"https://netbird.selfhosted.com:443", b.ManagementURL,
	).Replace(s)
	s = releaseTag.ReplaceAllString(s, b.Source+"/releases")
	s = docsURL.ReplaceAllLiteralString(s, b.Docs)
	return siteURL.ReplaceAllLiteralString(s, b.Website)
}

func names(s string, b Brand) string {
	s = oldIface.ReplaceAllLiteralString(s, b.Interface)
	return strings.NewReplacer(
		"io.netbird", b.BundleID,
		"netbird_installer_", b.Command+"_installer_",
		"NetBird", b.Name,
		"Netbird", b.Name,
		"netbird", b.Command,
	).Replace(s)
}

func rewriteText(s string, b Brand) string {
	s = addresses(s, b)
	var out strings.Builder
	last := 0
	for _, m := range protected.FindAllStringIndex(s, -1) {
		out.WriteString(names(s[last:m[0]], b))
		out.WriteString(s[m[0]:m[1]])
		last = m[1]
	}
	out.WriteString(names(s[last:], b))
	return out.String()
}

// rewriteGo changes string literals only. Imports, struct tags, identifiers
// and comments keep their original text so upstream changes still apply.
func rewriteGo(name string, src []byte, b Brand) ([]byte, error) {
	fset := token.NewFileSet()
	file, err := parser.ParseFile(fset, name, src, parser.SkipObjectResolution)
	if err != nil {
		return nil, err
	}
	skip := map[*ast.BasicLit]bool{}
	var lits []*ast.BasicLit
	ast.Inspect(file, func(n ast.Node) bool {
		switch v := n.(type) {
		case *ast.ImportSpec:
			return false
		case *ast.Field:
			if v.Tag != nil {
				skip[v.Tag] = true
			}
		case *ast.BasicLit:
			if v.Kind == token.STRING && !skip[v] {
				lits = append(lits, v)
			}
		}
		return true
	})
	var out bytes.Buffer
	last := 0
	for _, l := range lits {
		start, end := fset.Position(l.Pos()).Offset, fset.Position(l.End()).Offset
		out.Write(src[last:start])
		out.WriteString(rewriteText(string(src[start:end]), b))
		last = end
	}
	out.Write(src[last:])
	return out.Bytes(), nil
}

func rewriteLocale(src []byte, b Brand) []byte {
	return localeText.ReplaceAllFunc(src, func(m []byte) []byte {
		p := localeText.FindSubmatch(m)
		return []byte(string(p[1]) + rewriteText(string(p[2]), b) + string(p[3]))
	})
}
