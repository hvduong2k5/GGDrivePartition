// Windows-only bounded source manifest/copy helper. No source execution.
// All roots are validated private local lab paths by SRC-12 PowerShell.
package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"syscall"
	"time"
	"unicode"
	"unicode/utf8"
)

const (
	maxNodes=100000
	maxFile=128<<20
	maxBytes=512<<20
	maxDepth=32
	maxPath=512
)
type record struct {
	Path string
	Dir bool
	Size int64
	SHA256 string
	ModNano int64
}
type manifest struct {
	Rows []record
	Files,Dirs int
	Bytes int64
}
type result struct {
	Files,Directories int
	Bytes int64
	ReferenceContentHash,SourceBeforeContentHash,SourceAfterContentHash,DestinationContentHash string
	SourceBeforeMetadataHash,SourceAfterMetadataHash,DestinationMetadataHash string
}
func safeSegment(n string) bool {
	if n==""||n=="."||n==".."||len(n)>240||!utf8.ValidString(n)||strings.TrimSpace(n)!=n||strings.HasSuffix(n,".") {return false}
	base:=strings.ToUpper(strings.TrimRight(strings.SplitN(n,".",2)[0]," "))
	switch base {case "CON","PRN","AUX","NUL","CONIN$","CONOUT$":return false}
	rr:=[]rune(base)
	if len(rr)==4&&(strings.HasPrefix(base,"COM")||strings.HasPrefix(base,"LPT"))&&
		((rr[3]>='1'&&rr[3]<='9')||rr[3]=='¹'||rr[3]=='²'||rr[3]=='³'){return false}
	for _,r:=range n {
		if r<32||r==127||strings.ContainsRune("\\/:<>\"|?*~",r){return false}
		if r>126 {
			ignorable:=unicode.Properties["Other_Default_Ignorable_Code_Point"]
			if !(unicode.IsLetter(r)||unicode.IsMark(r)||unicode.IsNumber(r))||
				(ignorable!=nil&&unicode.Is(ignorable,r))||r==0x034f||(r>=0xfe00&&r<=0xfe0f)||(r>=0xe0100&&r<=0xe01ef){return false}
		}
	}
	return true
}
func localInfo(p string)(os.FileInfo,error) {
	fi,e:=os.Lstat(p)
	if e!=nil{return nil,e}
	attr,ok:=fi.Sys().(*syscall.Win32FileAttributeData)
	if !ok||attr.FileAttributes&syscall.FILE_ATTRIBUTE_REPARSE_POINT!=0||fi.Mode()&os.ModeSymlink!=0 {
		return nil,errors.New("reparse or unrecognized filesystem entry")
	}
	if !fi.IsDir()&&!fi.Mode().IsRegular(){return nil,errors.New("nonregular filesystem entry")}
	return fi,nil
}
func openRegular(p string)(*os.File,error) {
	if !filepath.IsAbs(p)||len(filepath.VolumeName(p))!=2{return nil,errors.New("invalid local file path")}
	// Extended absolute syntax only after wrapper and tree path validation.
	wide,e:=syscall.UTF16PtrFromString("\\\\?\\"+strings.ReplaceAll(p,"/","\\"))
	if e!=nil{return nil,e}
	// Open only existing regular data, do not follow a final reparse point,
	// deny concurrent writes/deletes on this file, and reject hard links
	// before reading any bytes (an outside file may share that inode).
	h,e:=syscall.CreateFile(wide,syscall.GENERIC_READ,syscall.FILE_SHARE_READ,nil,
		syscall.OPEN_EXISTING,syscall.FILE_ATTRIBUTE_NORMAL|syscall.FILE_FLAG_OPEN_REPARSE_POINT,0)
	if e!=nil{return nil,e}
	var info syscall.ByHandleFileInformation
	e=syscall.GetFileInformationByHandle(h,&info)
	if e!=nil||info.NumberOfLinks!=1||info.FileAttributes&(syscall.FILE_ATTRIBUTE_REPARSE_POINT|syscall.FILE_ATTRIBUTE_DIRECTORY)!=0 {
		syscall.CloseHandle(h)
		return nil,errors.New("unsafe regular file handle")
	}
	f:=os.NewFile(uintptr(h),p)
	if f==nil{syscall.CloseHandle(h);return nil,errors.New("invalid file handle")}
	return f,nil
}
func digestOpen(f *os.File,size int64)(string,error) {
	hash:=sha256.New()
	n,e:=io.Copy(hash,io.LimitReader(f,size+1))
	if e!=nil||n!=size{return "",errors.New("file size or read mismatch")}
	return hex.EncodeToString(hash.Sum(nil)),nil
}
func index(m manifest) map[string]record {
	out:=make(map[string]record,len(m.Rows))
	for _,r:=range m.Rows{out[r.Path]=r}
	return out
}
func scan(root string,expected map[string]record)(manifest,error) {
	var m manifest
	if !filepath.IsAbs(root){return m,errors.New("absolute root required")}
	aliases:=make(map[string]string)
	var visit func(string,string,int)error
	visit=func(full,rel string,depth int)error {
		if depth>maxDepth||len(rel)>maxPath||len(m.Rows)>=maxNodes{return errors.New("tree bounds exceeded")}
		// Reference defines the exact accepted path spelling. An unexpected
		// source path is refused prior to opening it or recursing into it.
		var wanted record
		if expected!=nil {var ok bool;wanted,ok=expected[rel];if !ok{return errors.New("unexpected source entry")}}
		key:=strings.ToUpper(rel)
		if old,ok:=aliases[key];ok&&old!=rel{return errors.New("case alias")}
		aliases[key]=rel
		fi,e:=localInfo(full)
		if e!=nil{return e}
		if fi.ModTime().Year()<1980||fi.ModTime().Year()>2100{return errors.New("unsupported modification timestamp")}
		row:=record{Path:rel,Dir:fi.IsDir(),ModNano:fi.ModTime().UnixNano()}
		if expected!=nil&&row.Dir!=wanted.Dir{return errors.New("source type mismatch")}
		if fi.IsDir(){
			m.Rows=append(m.Rows,row)
			if rel!="."{m.Dirs++}
			dir,e:=os.Open(full)
			if e!=nil{return e}
			defer dir.Close()
			for {
				items,readErr:=dir.ReadDir(128)
				for _,item:=range items{
					name:=item.Name()
					if !safeSegment(name){return errors.New("unsafe entry spelling")}
					child:=name
					if rel!="."{child=rel+"/"+name}
					if e=visit(filepath.Join(full,name),child,depth+1);e!=nil{return e}
				}
				if readErr==io.EOF{break}
				if readErr!=nil{return readErr}
			}
			return nil
		}
		if fi.Size()<0||fi.Size()>maxFile||m.Bytes+fi.Size()>maxBytes{return errors.New("file/data bounds exceeded")}
		if expected!=nil&&fi.Size()!=wanted.Size{return errors.New("source size mismatch")}
		f,e:=openRegular(full)
		if e!=nil{return e}
		st,e:=f.Stat()
		if e!=nil||st.Size()!=fi.Size()||st.ModTime().UnixNano()!=row.ModNano{f.Close();return errors.New("file changed")}
		row.Size=fi.Size()
		row.SHA256,e=digestOpen(f,row.Size)
		ce:=f.Close()
		if e!=nil||ce!=nil{return errors.New("file hashing failed")}
		if expected!=nil&&row.SHA256!=wanted.SHA256{return errors.New("source digest mismatch")}
		m.Rows=append(m.Rows,row)
		m.Files++
		m.Bytes+=row.Size
		return nil
	}
	if e:=visit(root,".",0);e!=nil{return m,e}
	if m.Files<1{return m,errors.New("empty source tree")}
	if expected!=nil&&len(m.Rows)!=len(expected){return m,errors.New("source missing entries")}
	sort.Slice(m.Rows,func(i,j int)bool{return m.Rows[i].Path<m.Rows[j].Path})
	return m,nil
}
func manifestHash(m manifest,metadata bool)(string,error) {
	hash:=sha256.New()
	enc:=json.NewEncoder(hash)
	for _,row:=range m.Rows{
		if !metadata{row.ModNano=0}
		if e:=enc.Encode(row);e!=nil{return "",e}
	}
	return hex.EncodeToString(hash.Sum(nil)),nil
}
func copyTree(src,dst string,before manifest) error {
	di,e:=localInfo(dst)
	if e!=nil||!di.IsDir(){return errors.New("invalid candidate root")}
	d,e:=os.Open(dst)
	if e!=nil{return e}
	items,e:=d.ReadDir(1)
	closeErr:=d.Close()
	if closeErr!=nil||e!=io.EOF||len(items)!=0{return errors.New("candidate root not empty")}
	for _,row:=range before.Rows{
		if row.Path=="."{continue}
		target:=filepath.Join(dst,filepath.FromSlash(row.Path))
		origin:=filepath.Join(src,filepath.FromSlash(row.Path))
		if row.Dir {
			if e=os.Mkdir(target,0700);e!=nil{return e}
			continue
		}
		in,e:=openRegular(origin)
		if e!=nil{return e}
		st,e:=in.Stat()
		if e!=nil||st.Size()!=row.Size||st.ModTime().UnixNano()!=row.ModNano{in.Close();return errors.New("source changed before copy")}
		out,e:=os.OpenFile(target,os.O_WRONLY|os.O_CREATE|os.O_EXCL,0600)
		if e!=nil{in.Close();return e}
		h:=sha256.New()
		n,copyErr:=io.Copy(io.MultiWriter(out,h),io.LimitReader(in,row.Size+1))
		inErr:=in.Close()
		outErr:=out.Close()
		if copyErr!=nil||inErr!=nil||outErr!=nil||n!=row.Size||hex.EncodeToString(h.Sum(nil))!=row.SHA256{return errors.New("copy bytes changed or incomplete")}
		mt:=time.Unix(0,row.ModNano)
		if e=os.Chtimes(target,mt,mt);e!=nil{return e}
	}
	// Set directory timestamps after children, deepest first (root included).
	for i:=len(before.Rows)-1;i>=0;i--{
		row:=before.Rows[i]
		if !row.Dir{continue}
		target:=dst
		if row.Path!="."{target=filepath.Join(dst,filepath.FromSlash(row.Path))}
		mt:=time.Unix(0,row.ModNano)
		if e=os.Chtimes(target,mt,mt);e!=nil{return e}
	}
	return nil
}
func run(source,reference,candidate string)(result,error) {
	var r result
	ref,e:=scan(reference,nil)
	if e!=nil{return r,e}
	expected:=index(ref)
	before,e:=scan(source,expected)
	if e!=nil{return r,e}
	if e=copyTree(source,candidate,before);e!=nil{return r,e}
	after,e:=scan(source,expected)
	if e!=nil{return r,e}
	dupe,e:=scan(candidate,expected)
	if e!=nil{return r,e}
	r.Files=before.Files;r.Directories=before.Dirs;r.Bytes=before.Bytes
	if r.ReferenceContentHash,e=manifestHash(ref,false);e!=nil{return r,e}
	if r.SourceBeforeContentHash,e=manifestHash(before,false);e!=nil{return r,e}
	if r.SourceAfterContentHash,e=manifestHash(after,false);e!=nil{return r,e}
	if r.DestinationContentHash,e=manifestHash(dupe,false);e!=nil{return r,e}
	if r.SourceBeforeMetadataHash,e=manifestHash(before,true);e!=nil{return r,e}
	if r.SourceAfterMetadataHash,e=manifestHash(after,true);e!=nil{return r,e}
	if r.DestinationMetadataHash,e=manifestHash(dupe,true);e!=nil{return r,e}
	if r.ReferenceContentHash!=r.SourceBeforeContentHash||r.SourceBeforeContentHash!=r.SourceAfterContentHash||
		r.SourceBeforeContentHash!=r.DestinationContentHash||r.SourceBeforeMetadataHash!=r.SourceAfterMetadataHash||
		r.SourceBeforeMetadataHash!=r.DestinationMetadataHash{return r,errors.New("manifest mismatch")}
	return r,nil
}
func main(){
	source:=flag.String("source","","immutable extracted source")
	reference:=flag.String("reference","","freshly authenticated extraction")
	candidate:=flag.String("candidate","","empty private candidate")
	flag.Parse()
	if *source==""||*reference==""||*candidate==""||flag.NArg()!=0{os.Exit(2)}
	r,e:=run(*source,*reference,*candidate)
	if e!=nil{fmt.Fprintln(os.Stderr,"SRC12_COPY_REFUSED");os.Exit(1)}
	if e=json.NewEncoder(os.Stdout).Encode(r);e!=nil{os.Exit(1)}
}
