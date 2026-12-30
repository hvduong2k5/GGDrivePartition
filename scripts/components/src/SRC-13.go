// Windows-only read-only independent source/work manifest comparator. No source execution.
// All roots are validated private local lab paths by SRC-13 PowerShell.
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
	"runtime"
	"path/filepath"
	"sort"
	"strings"
	"syscall"
	"unicode"
	"unicode/utf8"
	"unicode/utf16"
	"unsafe"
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
type change struct { Path,Kind string }
type result struct {
	Files,Directories int
	Bytes int64
	ReferenceContentHash,SourceBeforeContentHash,SourceAfterContentHash,SourceBeforeMetadataHash,SourceAfterMetadataHash string
	WorkContentHash,WorkMetadataHash string
	WorkAdded,WorkRemoved,WorkContentChanged,WorkTypeChanged,WorkMetadataOnly int
	Changes []change
	ChangesTruncated bool
}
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
func scan(root string,expected map[string]record,allowEmpty bool)(manifest,error) {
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
		key:="."
		if rel!="." {
			var keyErr error
			key,keyErr=pathKey(strings.Split(rel,"/"))
			if keyErr!=nil{return keyErr}
		}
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
					if e:=validSegment(name);e!=nil{return e}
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
	if !allowEmpty&&m.Files<1{return m,errors.New("empty source tree")}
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

var sourceChanged=errors.New("verified original source changed")
func sourceScan(root string, expected map[string]record)(manifest,error) {
	m,e:=scan(root,expected,false)
	if e==nil{return m,nil}
	switch e.Error(){
	case "unexpected source entry","source type mismatch","source size mismatch","source digest mismatch","source missing entries","empty source tree","file changed":
		return m,sourceChanged
	}
	return m,e
}
func addChange(r *result,path,kind string){
	switch kind{
	case "added": r.WorkAdded++
	case "removed": r.WorkRemoved++
	case "content": r.WorkContentChanged++
	case "type": r.WorkTypeChanged++
	case "metadata": r.WorkMetadataOnly++
	}
	if len(r.Changes)<512 {r.Changes=append(r.Changes,change{path,kind})}else{r.ChangesTruncated=true}
}
func compareWork(r *result,original,work manifest){
	origMap:=index(original);workMap:=index(work)
	all:=make(map[string]bool,len(origMap)+len(workMap))
	for k:=range origMap{all[k]=true}
	for k:=range workMap{all[k]=true}
	keys:=make([]string,0,len(all))
	for k:=range all{keys=append(keys,k)}
	sort.Strings(keys)
	for _,k:=range keys{
		o,hasO:=origMap[k];w,hasW:=workMap[k]
		switch {
		case !hasO: addChange(r,k,"added")
		case !hasW: addChange(r,k,"removed")
		case o.Dir!=w.Dir: addChange(r,k,"type")
		case o.Size!=w.Size||o.SHA256!=w.SHA256: addChange(r,k,"content")
		case o.ModNano!=w.ModNano: addChange(r,k,"metadata")
		}
	}
}
func run(source,reference,work,baseContent,baseMeta string)(result,error) {
	r:=result{Changes:[]change{}}
	if len(baseContent)!=64||len(baseMeta)!=64{return r,errors.New("invalid baseline digest")}
	if _,e:=hex.DecodeString(baseContent);e!=nil{return r,e}
	if _,e:=hex.DecodeString(baseMeta);e!=nil{return r,e}
	ref,e:=scan(reference,nil,false)
	if e!=nil{return r,e}
	expected:=index(ref)
	before,e:=sourceScan(source,expected)
	if e!=nil{return r,e}
	if r.ReferenceContentHash,e=manifestHash(ref,false);e!=nil{return r,e}
	if r.SourceBeforeContentHash,e=manifestHash(before,false);e!=nil{return r,e}
	if r.SourceBeforeMetadataHash,e=manifestHash(before,true);e!=nil{return r,e}
	if r.ReferenceContentHash!=r.SourceBeforeContentHash||r.SourceBeforeContentHash!=baseContent||r.SourceBeforeMetadataHash!=baseMeta{
		return r,sourceChanged
	}
	workTree,e:=scan(work,nil,true)
	if e!=nil{return r,e}
	after,e:=sourceScan(source,expected)
	if e!=nil{return r,e}
	if r.SourceAfterContentHash,e=manifestHash(after,false);e!=nil{return r,e}
	if r.SourceAfterMetadataHash,e=manifestHash(after,true);e!=nil{return r,e}
	if r.WorkContentHash,e=manifestHash(workTree,false);e!=nil{return r,e}
	if r.WorkMetadataHash,e=manifestHash(workTree,true);e!=nil{return r,e}
	if r.SourceBeforeContentHash!=r.SourceAfterContentHash||r.SourceBeforeMetadataHash!=r.SourceAfterMetadataHash{
		return r,sourceChanged
	}
	r.Files=before.Files;r.Directories=before.Dirs;r.Bytes=before.Bytes
	compareWork(&r,before,workTree)
	return r,nil
}
func main(){
	source:=flag.String("source","","immutable original source")
	reference:=flag.String("reference","","fresh signed extraction")
	work:=flag.String("work","","profile work tree")
	baseContent:=flag.String("baseline-content","","actual SRC-12 source SHA manifest")
	baseMeta:=flag.String("baseline-metadata","","actual SRC-12 source metadata SHA manifest")
	flag.Parse()
	if *source==""||*reference==""||*work==""||flag.NArg()!=0{os.Exit(2)}
	r,e:=run(*source,*reference,*work,*baseContent,*baseMeta)
	if e!=nil{
		// Only fixed codes; never emit raw filesystem errors or relative names.
		if errors.Is(e,sourceChanged){fmt.Fprintln(os.Stderr,"SRC13_ORIGINAL_CHANGED")}else{fmt.Fprintln(os.Stderr,"SRC13_VERIFY_REFUSED")}
		os.Exit(1)
	}
	if e=json.NewEncoder(os.Stdout).Encode(r);e!=nil{os.Exit(1)}
}
