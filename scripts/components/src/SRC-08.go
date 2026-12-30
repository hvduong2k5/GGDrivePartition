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
	"path/filepath"
	"strings"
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
	return len(s)==4 && (strings.HasPrefix(s,"COM") || strings.HasPrefix(s,"LPT")) && s[3]>='1' && s[3]<='9'
}

func partsFor(name, prefix string, dir bool) ([]string, error) {
	// Archive paths are intentionally conservative ASCII to avoid filesystem
	// case-fold/Unicode aliases. Reject rather than normalize ambiguous names.
	if dir && strings.HasSuffix(name, "/") { name = strings.TrimSuffix(name, "/") }
	if name==prefix && dir { return []string{},nil }
	if !strings.HasPrefix(name,prefix+"/") { return nil,errors.New("entry outside exact source root") }
	rel:=strings.TrimPrefix(name,prefix+"/")
	if len(rel)==0 || len(rel)>maxPath { return nil,errors.New("invalid entry path length") }
	parts:=strings.Split(rel,"/")
	if len(parts)>maxDepth { return nil,errors.New("entry path too deep") }
	for _,p:=range parts {
		if p=="" || p=="." || p==".." || len(p)>240 || p[0]==' ' || strings.HasSuffix(p,".") || strings.HasSuffix(p," ") || reserved(p) {
			return nil,errors.New("unsafe path segment")
		}
		for _,b:=range []byte(p) {
			if b<32 || b>126 || strings.ContainsRune("\\:<>\"|?*~",rune(b)) { return nil,errors.New("unsafe or ambiguous path character") }
		}
	}
	return parts,nil
}

func safeGlobal(h *tar.Header) bool {
	// git archive emits a metadata-only global PAX comment containing commit
	// ID. No other global metadata allowed; this entry is never materialized.
	if h.Name!="pax_global_header" || h.Size!=0 || h.Linkname!="" || len(h.PAXRecords)!=1 { return false }
	comment,ok:=h.PAXRecords["comment"]
	if !ok || (len(comment)!=40 && len(comment)!=64) { return false }
	_,err:=hex.DecodeString(comment)
	return err==nil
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
			if globalSeen || entries!=1 || !safeGlobal(h) {return r,errors.New("unapproved global PAX header")}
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
			key:=strings.ToUpper(spelling)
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

func main() {
	archive:=flag.String("archive","","verified source archive")
	stage:=flag.String("stage","","empty private staging directory")
	prefix:=flag.String("prefix","","expected top-level source directory")
	flag.Parse()
	if *archive==""||*stage==""||*prefix==""||flag.NArg()!=0 {fmt.Fprintln(os.Stderr,"invalid extractor arguments");os.Exit(2)}
	res,e:=extract(*archive,*stage,*prefix)
	if e!=nil {fmt.Fprintln(os.Stderr,"safe extraction refused or failed");os.Exit(1)}
	if e=json.NewEncoder(os.Stdout).Encode(res);e!=nil{os.Exit(1)}
}
