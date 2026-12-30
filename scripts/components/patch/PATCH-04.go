// Read-only helper for PATCH-04. Invoked with "go run" and standard library only.
package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io"
	"os"
	"strconv"
	"unicode/utf8"
)

type Import struct {
	Alias string
	Path string
	StartOffset int
	EndOffset int
	PathStartOffset int
	PathEndOffset int
	DeclStartOffset int
	DeclEndOffset int
}
type Comment struct {
	Text string
	StartOffset int
	EndOffset int
}
type Result struct {
	Package string
	Imports []Import
	Comments []Comment
	SourceLength int
	ImportDeclCount int
	OtherDeclCount int
}

func parseFile(path string) (Result, error) {
	r := Result{Imports: []Import{}, Comments: []Comment{}}
	fi, err := os.Stat(path)
	if err != nil { return r, err }
	if !fi.Mode().IsRegular() { return r, errors.New("not a regular file") }
	const limit = 4 * 1024 * 1024
	if fi.Size() > limit { return r, errors.New("source exceeds 4 MiB") }
	f, err := os.Open(path)
	if err != nil { return r, err }
	defer f.Close()
	src, err := io.ReadAll(io.LimitReader(f, limit+1))
	if err != nil { return r, err }
	if len(src) > limit || !utf8.Valid(src) { return r, errors.New("oversized source or invalid UTF-8") }
	fs := token.NewFileSet()
	tree, err := parser.ParseFile(fs, path, src, parser.ParseComments | parser.SkipObjectResolution)
	if err != nil { return r, err }
	tf := fs.File(tree.Pos())
	r.SourceLength = len(src)
	r.Package = tree.Name.Name
	for _, d := range tree.Decls {
		g, ok := d.(*ast.GenDecl)
		if !ok || g.Tok != token.IMPORT {
			r.OtherDeclCount++
			continue
		}
		r.ImportDeclCount++
		for _, spec := range g.Specs {
			s, ok := spec.(*ast.ImportSpec)
			if !ok { return r, errors.New("unexpected import spec") }
			name := ""
			if s.Name != nil { name = s.Name.Name }
			val, err := strconv.Unquote(s.Path.Value)
			if err != nil { return r, err }
			pathStart := tf.Offset(s.Path.Pos())
			pathEnd := tf.Offset(s.Path.End())
			if src[pathStart] == '`' {
				end := bytes.IndexByte(src[pathStart+1:], '`')
				if end < 0 { return r, errors.New("unterminated raw import path") }
				pathEnd = pathStart + end + 2
			}
			declEnd := tf.Offset(g.End())
			if !g.Rparen.IsValid() { declEnd = pathEnd }
			r.Imports = append(r.Imports, Import{
				Alias: name, Path: val,
				StartOffset: tf.Offset(s.Pos()), EndOffset: pathEnd,
				PathStartOffset: pathStart, PathEndOffset: pathEnd,
				DeclStartOffset: tf.Offset(g.Pos()), DeclEndOffset: declEnd,
			})
		}
	}
	// Preserve exact comment bytes including build directives and CRLF; Go's
	// AST normalizes CR characters in Comment.Text, so locate actual terminators.
	for _, grp := range tree.Comments {
		for _, c := range grp.List {
			a := tf.Offset(c.Slash)
			b := a+2
			if src[a+1]=='/' {
				for b<len(src) && src[b]!='\n' { b++ }
			} else {
				for b+1<len(src) && !(src[b]=='*' && src[b+1]=='/') { b++ }
				b += 2
			}
			if b>len(src) { return r, errors.New("invalid comment terminator") }
			r.Comments = append(r.Comments, Comment{string(src[a:b]),a,b})
		}
	}
	return r, nil
}

func main() {
	path := flag.String("source", "", "Go source file")
	flag.Parse()
	if *path == "" || flag.NArg()!=0 { fmt.Fprintln(os.Stderr,"expected -source"); os.Exit(2) }
	res, err := parseFile(*path)
	if err != nil { fmt.Fprintln(os.Stderr,err); os.Exit(1) }
	if err := json.NewEncoder(os.Stdout).Encode(res); err != nil { fmt.Fprintln(os.Stderr,err); os.Exit(1) }
}
