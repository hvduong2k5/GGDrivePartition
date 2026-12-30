// Extract the verified ordinary Rclone source archive into an empty private
// staging directory. No source is executed and no archived permissions applied.
package main

import (
	"archive/tar"
	"bufio"
	"compress/gzip"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"runtime"
	"path/filepath"
	"strings"
	"syscall"
	"unicode"
	"unicode/utf8"
	"unicode/utf16"
	"unsafe"
)

const (
	maxArchive = 256 << 20
	maxData = 512 << 20
	maxStream = 640 << 20
	maxFile = 128 << 20
	maxEntries = 50000
	maxNodes = 100000
	maxPath = 512
	maxDepth = 32
)
type node struct { spelling string; dir, explicit bool }
type result struct { Files int; Directories int; Bytes int64; Prefix string }

func reserved(s string) bool {
	s = strings.ToUpper(strings.SplitN(s, ".", 2)[0])
	s = strings.TrimRight(s, " ")
	switch s {
	case "CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$":
		return true
	}
	rs:=[]rune(s)
	return len(rs)==4 && (strings.HasPrefix(s,"COM") || strings.HasPrefix(s,"LPT")) &&
		((rs[3]>='1' && rs[3]<='9') || rs[3]=='¹' || rs[3]=='²' || rs[3]=='³')
}
func validSegment(s string) error {
	if !utf8.ValidString(s) {return errors.New("invalid-utf8-path")}
	if s=="" || s=="." || s==".." || len(s)>240 || len(utf16.Encode([]rune(s)))>240 || strings.TrimSpace(s)!=s || strings.HasSuffix(s,".") || reserved(s) {
		return errors.New("unsafe path segment")
	}
	for _,r:=range s {
		if r<32 || r==127 || strings.ContainsRune("\\:<>\"|?*~",r) {return errors.New("unsafe or ambiguous path character")}
		if r>126 {
			// Legitimate upstream test data includes Unicode scripts and
			// combining marks. Only letters, marks and numbers are allowed;
			// reject format/control/bidi/default-ignorable codepoints.
			otherIgnorable:=unicode.Properties["Other_Default_Ignorable_Code_Point"]
			if !(unicode.IsLetter(r)||unicode.IsMark(r)||unicode.IsNumber(r)) ||
				(otherIgnorable!=nil && unicode.Is(otherIgnorable,r)) ||
				r==0x034f || (r>=0xfe00 && r<=0xfe0f) || (r>=0xe0100 && r<=0xe01ef) {
				return errors.New("unsupported-unicode-path-character")
			}
		}
	}
	return nil
}

// The extractor runs only in a Windows local lab. Use Windows' own Unicode
// NFC implementation with the system DLL loaded by absolute path, no network
// modules. Never replace the original spelling: NFC is only a collision key.
var normalizeProc *syscall.LazyProc
func normalizeNFC(s string) (string,error) {
	if len(s)==utf8.RuneCountInString(s) {return s,nil}
	if normalizeProc==nil {
		// kernel32 is a Windows KnownDLL; retrieve actual system directory.
		dirBuf:=make([]uint16,32768)
		kernel:=syscall.NewLazyDLL("kernel32.dll")
		getDir:=kernel.NewProc("GetSystemDirectoryW")
		if err:=getDir.Find();err!=nil{return "",errors.New("normalization-unavailable")}
		n,_,_:=getDir.Call(uintptr(unsafe.Pointer(&dirBuf[0])),uintptr(len(dirBuf)))
		if n==0 || n>=uintptr(len(dirBuf)){return "",errors.New("normalization-unavailable")}
		systemDir:=syscall.UTF16ToString(dirBuf[:int(n)])
		if !filepath.IsAbs(systemDir){return "",errors.New("normalization-unavailable")}
		lib:=syscall.NewLazyDLL(filepath.Join(systemDir,"Normaliz.dll"))
		if err:=lib.Load();err!=nil{return "",errors.New("normalization-unavailable")}
		proc:=lib.NewProc("NormalizeString")
		if err:=proc.Find();err!=nil{return "",errors.New("normalization-unavailable")}
		normalizeProc=proc
	}
	src,err:=syscall.UTF16FromString(s)
	if err!=nil || len(src)<2{return "",errors.New("normalization-invalid-input")}
	n,_,_:=normalizeProc.Call(1,uintptr(unsafe.Pointer(&src[0])),uintptr(len(src)-1),0,0)
	runtime.KeepAlive(src)
	need:=int32(n)
	if need<0 {need=-need}
	if need<=0 || need>4096{return "",errors.New("normalization-failed")}
	for tries:=0;tries<2;tries++ {
		dst:=make([]uint16,int(need))
		n,_,_:=normalizeProc.Call(1,uintptr(unsafe.Pointer(&src[0])),uintptr(len(src)-1),uintptr(unsafe.Pointer(&dst[0])),uintptr(len(dst)))
		runtime.KeepAlive(src)
		runtime.KeepAlive(dst)
		written:=int32(n)
		if written>0 && written<=int32(len(dst)) {return syscall.UTF16ToString(dst[:int(written)]),nil}
		if written<0 && -written>need && -written<=4096 {need=-written;continue}
		break
	}
	return "",errors.New("normalization-failed")
}
func pathKey(parts []string)(string,error) {
	key:=make([]string,len(parts))
	for i,p:=range parts {
		n,err:=normalizeNFC(p)
		if err!=nil{return "",err}
		if err=validSegment(n);err!=nil{return "",err}
		key[i]=strings.ToUpper(n)
	}
	return strings.Join(key,"/"),nil
}
func partsFor(name, prefix string, dir bool) ([]string, error) {
	if !utf8.ValidString(name) {return nil,errors.New("invalid-utf8-path")}
	if dir && strings.HasSuffix(name, "/") { name = strings.TrimSuffix(name, "/") }
	if name==prefix && dir { return []string{},nil }
	if !strings.HasPrefix(name,prefix+"/") { return nil,errors.New("entry outside exact source root") }
	rel:=strings.TrimPrefix(name,prefix+"/")
	if len(rel)==0 || len(rel)>maxPath { return nil,errors.New("invalid entry path length") }
	parts:=strings.Split(rel,"/")
	if len(parts)>maxDepth { return nil,errors.New("entry path too deep") }
	for _,p:=range parts {
		if err:=validSegment(p);err!=nil{return nil,err}
	}
	return parts,nil
}

func validateGlobal(h *tar.Header) error {
	// git archive emits a metadata-only global PAX comment containing commit
	// ID. No other global metadata allowed; this entry is never materialized.
	if h.Name!="pax_global_header" {return errors.New("global-pax-name")}
	if h.Size!=0 || h.Linkname!="" {return errors.New("global-pax-size-link")}
	if len(h.PAXRecords)!=1 {return errors.New("global-pax-key-count")}
	comment,ok:=h.PAXRecords["comment"]
	if !ok || (len(comment)!=40 && len(comment)!=64) { return errors.New("global-pax-comment-format") }
	if _,err:=hex.DecodeString(comment);err!=nil {return errors.New("global-pax-comment-format")}
	return nil
}
func validatePAX(h *tar.Header) error {
	for key:=range h.PAXRecords {
		// The Go reader supplies effective Path/Size; those are checked
		// independently. Do not apply metadata, xattrs or sparse files.
		switch key {
		case "path","size","mtime","atime","ctime","uid","gid","uname","gname","comment":
		default: return errors.New("unapproved PAX metadata")
		}
	}
	return nil
}

func extract(archive, destination, prefix string) (result,error) {
	r:=result{Prefix:prefix}
	if !filepath.IsAbs(archive) || !filepath.IsAbs(destination) || prefix=="" { return r,errors.New("expected absolute archive and staging paths") }
	ai,err:=os.Lstat(archive)
	if err!=nil { return r,err }
	if !ai.Mode().IsRegular() || ai.Size()<=0 || ai.Size()>maxArchive { return r,errors.New("invalid compressed archive size/type") }
	di,err:=os.Lstat(destination)
	if err!=nil { return r,err }
	if !di.IsDir() || di.Mode()&os.ModeSymlink!=0 { return r,errors.New("invalid destination root") }
	initial,err:=os.ReadDir(destination)
	if err!=nil{return r,err}
	if len(initial)!=0{return r,errors.New("destination is not empty")}
	f,err:=os.Open(archive)
	if err!=nil{return r,err}
	defer f.Close()
	buffered:=bufio.NewReader(f)
	z,err:=gzip.NewReader(buffered)
	if err!=nil{return r,err}
	defer z.Close()
	z.Multistream(false)
	limited:=&io.LimitedReader{R:z,N:maxStream}
	tr:=tar.NewReader(limited)
	seen:=make(map[string]node)
	rootExplicit:=false
	globalSeen:=false
	entries:=0
	for {
		before:=limited.N
		h,e:=tr.Next()
		if e==io.EOF {
			if before-limited.N<1024 {return r,errors.New("missing tar end blocks")}
			break
		}
		if e!=nil {return r,e}
		entries++
		if entries>maxEntries {return r,errors.New("archive entry limit exceeded")}
		if h.Typeflag==tar.TypeXGlobalHeader {
			if globalSeen || entries!=1 {return r,errors.New("global-pax-position")}
			if e=validateGlobal(h);e!=nil{return r,e}
			globalSeen=true
			continue
		}
		isDir:=h.Typeflag==tar.TypeDir
		if !isDir && h.Typeflag!=tar.TypeReg && h.Typeflag!=tar.TypeRegA {return r,errors.New("links and special entries are not allowed")}
		if h.Linkname!="" {return r,errors.New("link target not allowed")}
		if e=validatePAX(h);e!=nil{return r,e}
		parts,e:=partsFor(h.Name,prefix,isDir)
		if e!=nil{return r,e}
		if len(parts)==0 {
			if rootExplicit || h.Size!=0 {return r,errors.New("duplicate/invalid source root")}
			rootExplicit=true
			continue
		}
		if h.Size<0 || h.Size>maxFile || (isDir && h.Size!=0) || (!isDir && r.Bytes+h.Size>maxData) {
			return r,errors.New("file/data limit exceeded")
		}
		for i:=0;i<len(parts);i++ {
			spelling:=strings.Join(parts[:i+1],"/")
			key,e:=pathKey(parts[:i+1])
			if e!=nil{return r,e}
			wantDir:=i<len(parts)-1 || isDir
			explicit:=i==len(parts)-1
			if old,ok:=seen[key];ok {
				if old.spelling!=spelling || old.dir!=wantDir || (explicit && old.explicit) {
					return r,errors.New("case alias, duplicate or file/directory collision")
				}
				if explicit {old.explicit=true;seen[key]=old}
				continue
			}
			if len(seen)>=maxNodes {return r,errors.New("archive node limit exceeded")}
			target:=filepath.Join(destination,filepath.FromSlash(spelling))
			rel,e:=filepath.Rel(destination,target)
			if e!=nil || rel=="." || rel==".." || strings.HasPrefix(rel,".."+string(os.PathSeparator)) || filepath.IsAbs(rel) {
				return r,errors.New("entry escaped destination")
			}
			if wantDir {
				// Do not use MkdirAll: unexpected existing directory or native
				// case/short-name alias is an error rather than an overwrite.
				if e=os.Mkdir(target,0700);e!=nil{return r,e}
				r.Directories++
			} else {
				out,e:=os.OpenFile(target,os.O_WRONLY|os.O_CREATE|os.O_EXCL,0600)
				if e!=nil{return r,e}
				n,copyErr:=io.CopyN(out,tr,h.Size)
				closeErr:=out.Close()
				if copyErr!=nil || closeErr!=nil || n!=h.Size {return r,errors.New("file extraction failed or truncated")}
				r.Bytes+=n
				r.Files++
			}
			seen[key]=node{spelling:spelling,dir:wantDir,explicit:explicit}
		}
	}
	if r.Files==0{return r,errors.New("archive contains no regular files")}
	// Verify gzip EOF/CRC and allow only zero tar padding (not concatenated
	// archive members or hidden content after the tar end-of-archive blocks).
	buf:=make([]byte,65536)
	for {
		n,e:=limited.Read(buf)
		for _,b:=range buf[:n] {if b!=0{return r,errors.New("nonzero content after tar end")}}
		if e==io.EOF {break}
		if e!=nil{return r,e}
	}
	if limited.N<=0{return r,errors.New("expanded stream bound exceeded")}
	if _,e:=buffered.Peek(1);e!=io.EOF {return r,errors.New("unexpected compressed trailing content")}
	return r,nil
}


// Only fixed diagnostic codes are written; never include the tar path, header,
// archive content, generated filesystem error strings or user values.
func diagnostic(e error) string {
	switch e.Error() {
	case "entry outside exact source root": return "entry-outside-prefix"
	case "invalid entry path length": return "path-length"
	case "entry path too deep": return "path-depth"
	case "unsafe path segment": return "unsafe-path-segment"
	case "unsafe or ambiguous path character": return "unsafe-path-character"
	case "invalid-utf8-path", "unsupported-unicode-path-character", "normalization-unavailable", "normalization-invalid-input", "normalization-failed": return e.Error()
	case "global-pax-name", "global-pax-size-link", "global-pax-key-count", "global-pax-comment-format", "global-pax-position": return e.Error()
	case "unapproved PAX metadata": return "unapproved-pax-metadata"
	case "links and special entries are not allowed": return "entry-link-or-special"
	case "link target not allowed": return "entry-link-target"
	case "duplicate/invalid source root": return "duplicate-root"
	case "file/data limit exceeded": return "file-data-limit"
	case "case alias, duplicate or file/directory collision": return "path-collision"
	case "archive node limit exceeded": return "node-limit"
	case "archive entry limit exceeded": return "entry-limit"
	case "entry escaped destination": return "entry-escaped-destination"
	case "file extraction failed or truncated": return "file-extraction-truncated"
	case "archive contains no regular files": return "empty-archive"
	case "nonzero content after tar end": return "nonzero-trailing-tar"
	case "missing tar end blocks": return "missing-tar-end-blocks"
	case "expanded stream bound exceeded": return "expanded-stream-limit"
	case "unexpected compressed trailing content": return "trailing-gzip-content"
	case "invalid compressed archive size/type": return "invalid-archive"
	case "invalid destination root", "destination is not empty": return "invalid-stage-root"
	}
	switch {
	case errors.Is(e,tar.ErrHeader):return "malformed-tar-header"
	case errors.Is(e,tar.ErrInsecurePath):return "insecure-tar-path"
	case errors.Is(e,gzip.ErrHeader):return "malformed-gzip-header"
	case errors.Is(e,gzip.ErrChecksum):return "gzip-checksum-failed"
	case errors.Is(e,io.ErrUnexpectedEOF):return "unexpected-eof"
	case errors.Is(e,os.ErrExist):return "filesystem-existing-entry"
	case errors.Is(e,os.ErrPermission):return "filesystem-permission"
	default:return "other-io-or-parser-error"
	}
}

func main() {
	archive:=flag.String("archive","","verified source archive")
	stage:=flag.String("stage","","empty private staging directory")
	prefix:=flag.String("prefix","","expected top-level source directory")
	flag.Parse()
	if *archive==""||*stage==""||*prefix==""||flag.NArg()!=0 {fmt.Fprintln(os.Stderr,"invalid extractor arguments");os.Exit(2)}
	res,e:=extract(*archive,*stage,*prefix)
	if e!=nil {fmt.Fprintln(os.Stderr,"SRC08_DIAG:"+diagnostic(e));os.Exit(1)}
	if e=json.NewEncoder(os.Stdout).Encode(res);e!=nil{os.Exit(1)}
}
