#Requires AutoHotkey v2.0
#DllLoad "minizip.dll"	; https://github.com/zlib-ng/minizip-ng/
#DllLoad "libdeflate.dll"
#DllLoad "unrar64.dll"
#DllLoad "ImageMagick\Core_RL_MagickWand_.dll"

OnExit ExitFunc
DllCall("Core_RL_MagickWand_.dll\MagickWandGenesis")
uz:=DllCall("minizip\mz_zip_reader_create","Ptr")
z:=DllCall("minizip\mz_zip_writer_create","Ptr")
DllCall("minizip\mz_zip_writer_set_raw","Ptr",z,"Int",1)
ld:=DllCall("libdeflate\libdeflate_alloc_compressor","Int",12,"Ptr")

src:=Buffer(4096*1024)			; source buffer
out:=Buffer(4096*1024)			; output buffer
utf:=Buffer(4096)				; utf filename buffer
fi:= Buffer(8+A_PtrSize*8+48+8,0)	; file info
NumPut("UInt",0x140a3f,fi)		; version
NumPut("Short",2 | 1<<11,fi,4)	; deflate max | utf
NumPut("Short",8,fi,6)			; compression method
NumPut("Ptr",utf.ptr,fi,8+A_PtrSize*4+48)	; filename

SetWorkingDir A_InitialWorkingDir
if !A_Args.length {
	Loop Files, "*.zip" 
		if !InStr(A_LoopFileName, " bpg.zip") && !FileExist(SubStr(A_LoopFilename,1,-4) " bpg.zip")
			bpg(A_LoopFileName)	
	Loop Files, "*.rar" 
		if !InStr(A_LoopFileName, " bpg.zip") && !FileExist(SubStr(A_LoopFilename,1,-4) " bpg.zip")
			bpg(A_LoopFileName)	
	Loop Files, "*.*", "D"
		bpg(A_LoopFileName)
} else Loop A_Args.length
	bpg(A_Args[A_Index])
msgbox "done"

ExitFunc(ExitReason, ExitCode) {
	global z, uz
	DllCall("Core_RL_MagickWand_.dll\MagickWandTerminus")
	DllCall("minizip\mz_zip_reader_delete","Ptr*",&uz)
	DllCall("minizip\mz_zip_writer_delete","Ptr*",&z)
	DllCall("libdeflate\libdeflate_free_compressor","Ptr",ld)
}

rar_err(err) {
	static msg := ["Not enough memory", "Bad data (broken header/CRC error)", "Bad archive", "Unknown encryption", "Cannot open file", "Cannot create file", "Cannot close file", "Cannot read file", "Cannot write file", "Buffer too small", "Unknown error", "Missing password", "Reference error", "Invalid password"]
	if err>10
		MsgBox("Rar Err#" err ": " msg[err-10])
	return err
}

rar_open(fn, mode:=1) {	; OpenMode, 0=list, 1=test/extract, 2=read headers incl split archives
	static RAROpenArchiveDataEx := Buffer(A_PtrSize*5+132,0)
	; char         *ArcName;      ;0	0	Point to zero terminated Ansi archive name or NULL if Unicode name specified. 	
	; wchar_t      *ArcNameW;     ;4   8	Point to zero terminated Unicode archive name or NULL.
	; unsigned int  OpenMode;     ;8	16	RAR_OM_LIST = 0 (Read file headers); RAR_OM_EXTRACT = 1 (test/extract); RAR_OM_LIST_INCSPLIT = 2 (read file headers incl split archives)
	; unsigned int  OpenResult;   ;12	20	0 Success, ERAR_NO_MEMORY not enough memory, ERAR_BAD_DATA archive header broken, ERAR_UNKNOWN_FORMAT unknown encryption, EBAR_EOPEN open error, ERAR_BAD_PASSWORD invalid password (only for RAR5 archives)
	; char         *CmtBuf;       ;16	24	buffer for comments (max 64kb), if nul comment not read
	; unsigned int  CmtBufSize;   ;20	32	max size of comment buffer
	; unsigned int  CmtSize;      ;24  36	size of comment stored
	; unsigned int  CmtState;     ;28  40	0 No comments, 1 Comments read, ERAR_NO_MEMORY Not enough memory to extract comments, ERAR_BAD_DATA Broken comment, ERAR_SMALL_BUF Buffer is too small, comments are not read completely.
	; unsigned int  Flags;        ;32  44	1 archive volume, 2 comment present, 4 locked archive, 8 solid, 16 new naming scheme (volname.partN.rar), 32 authenticity info present (obsolete), 64 recovery record present, 128 headers encrypted, 256 first volume (RAR3.0 or later)
	; UNRARCALLBACK Callback;     ;36  48	callback address to process UnRAR events
	; LPARAM        UserData		;40  56	Userdefined data to pass to callback
	; unsigned int  Reserved[28]	;44  64	Reserved for future use, must be zero
							;152 172
	Numput("Ptr",StrPtr(fn),"UInt", mode, RAROpenArchiveDataEx, A_PtrSize)
	rar:=DllCall("unrar64\RAROpenArchiveEx", "Ptr", RAROpenArchiveDataEx, "Ptr")
	rar_err(NumGet(RAROpenArchiveDataEx, A_PtrSize*2+4, "UInt"))
	return rar
}

zip_open(fn,mode) {	; mode = r, w, a
	StrPut(fn,utf:=Buffer(StrPut(fn,"UTF-8")),"UTF-8")
	if mode="r" {
		if err := DllCall("minizip\mz_zip_reader_open_file","Ptr",uz,"Ptr",utf,"Int") 
			throw Error("Cannot open " fn " for reading")
	} else if err := DllCall("minizip\mz_zip_writer_open_file","Ptr",z,"Ptr",utf,"Int64",0,"Int", mode="a" && FileExist(fn)!="","Int") 
			throw Error("Cannot open " fn " for writing")
}

zip_addraw(buf,size,method) {
	NumPut("Short",method,fi,6)			; compression method deflate
	NumPut("Int64",size,fi,8+A_PtrSize*4)
	DllCall("minizip\mz_zip_writer_entry_open","Ptr",z,"Ptr",fi)
	DllCall("minizip\mz_zip_writer_entry_write","Ptr",z,"Ptr",buf,"Int",size)
	DllCall("minizip\mz_zip_writer_entry_close","Ptr",z)
}

zip_add(fn,dest?) {
	global src, out
	if IsSet(dest)
		StrPut(dest,utf,"UTF-8")
	else StrPut(fn,utf,"UTF-8")

	sz:=FileGetSize(fn)
	if src.size < sz 
		src := Buffer((sz + 4095) & ~4095)
	f:=FileOpen(fn,"r")
	f.RawRead(src,sz)

	if out.size < sz
		out := Buffer((sz + 4095) & ~4095)

	crc := DllCall("libdeflate\libdeflate_crc32","UInt",0,"Ptr",src,"Int64",sz,"UInt")
	NumPut("Int64",FileGetTime(fn),fi,8)
	NumPut("UInt",crc,fi,8+A_PtrSize*3)
	NumPut("Int64",sz,fi,8+A_PtrSize*4+8)

	if compsz := DllCall("libdeflate\libdeflate_deflate_compress","Ptr",ld,"Ptr",src,"Int",sz,"Ptr",out,"Int",sz) 
		zip_addraw(out,compsz,8) 		; compression method deflate
	else zip_addraw(src,sz,0)			; compression method raw

	; DllCall("minizip\mz_zip_writer_add_file","Ptr",z,"Ptr",utf,"Ptr",zn)	; mz_zip_writer_add_file(zip_writer, path, filename_in_zip)
}

bpg(fn) {
	if FileExist(fn) {
		if InStr(FileGetAttrib(fn),"D") {	; bpg directory
			dir := A_WorkingDir
			Loop Files,fn,"D"
				zfn := A_LoopFileFullPath " bpg.zip"
			lst := "`n"
			if FileExist(zfn) {	; if dir bpg.zip already exists
				zip_open(zfn,"r")
				err:=DllCall("minizip\mz_zip_reader_goto_first_entry","Ptr",uz)
				while !err {
					if !DllCall("minizip\mz_zip_reader_entry_get_info","Ptr",uz,"Ptr*",&i:=0)
						lst .= StrGet(NumGet(i,8 + A_PtrSize *4 + 48,"Ptr"),"utf-8") "`n"
					err:=DllCall("minizip\mz_zip_reader_goto_next_entry","Ptr",uz)
				}
				lst := StrReplace(lst,"/","\")
			}
			SetWorkingDir(fn), n:=1

			Loop Files, "*.*", "R" {	
				if InStr(lst,"`n" A_LoopFilePath "`n")	; don't compress if already exists in file
					continue
				A_IconTip := fn "\" A_LoopFilename " (" n++ ") "
				if p:=RegExMatch(A_LoopFilePath,"i)\.(png|jpe?g|webp|jfif|gif|bmp)$") {
					bpgfile := SubStr(A_LoopFilePath,1,p) "bpg"
					if InStr(lst,"`n" bpgfile "`n") 
						continue
					if out := bpgenc(A_LoopFilePath,"R:\TEMP\i.bpg") {
						if !IsSet(first)
							first:=zip_open(zfn,"a")
						zip_add(out,bpgfile)
						continue
					}
				}
				; if !IsSet(first)
				;	first:=zip_open(zfn,"a")
				; zip_add(A_LoopFilePath)
			}
			SetWorkingDir(dir)
		} else if InStr(fn,".zip") {	; bpg xxx.zip
			lst := "`n"
			if FileExist(zfn := SubStr(fn,1,-4) " bpg.zip") {
				zip_open(zfn,"r")
				err:=DllCall("minizip\mz_zip_reader_goto_first_entry","Ptr",uz)
				while !err {
					if !DllCall("minizip\mz_zip_reader_entry_get_info","Ptr",uz,"Ptr*",&i:=0)
						lst .= StrGet(NumGet(i,8 + A_PtrSize *4 + 48,"Ptr"),"utf-8") "`n"
					err:=DllCall("minizip\mz_zip_reader_goto_next_entry","Ptr",uz)
				}
				lst := StrReplace(lst,"/","\")
			}
			;	return
			zip_open(fn,"r")
			err:=DllCall("minizip\mz_zip_reader_goto_first_entry","Ptr",uz)
			while !err {
				if !DllCall("minizip\mz_zip_reader_entry_get_info","Ptr",uz,"Ptr*",&i:=0) {
					s := StrReplace(StrGet(NumGet(i,8 + A_PtrSize *4 + 48,"Ptr"),"utf-8"),"/","\")	; filename, change / to \
					A_IconTip := fn ": " s " (" A_Index ") "
					if !InStr(lst, "`n" s)
					&& RegExMatch(s,"i)(.+\.)(png|jpe?g|webp|jfif|gif|bmp)$",&x)
					&& !InStr(lst, "`n" bpgfile:= x.1 "bpg") {
						FileDelete("R:\TEMP\*.*")
						dest := "R:\TEMP\i." x.2
						if DllCall("minizip\mz_zip_reader_entry_save_file","Ptr",uz,"AStr",dest,"Int")
							MsgBox(s ": cannnot extract")
						if !IsSet(first)
							first:=zip_open(zfn,"a")
						if out := bpgenc(dest,"R:\TEMP\i.bpg")
							zip_add(out,bpgfile)
						else zip_add(dest,s)
					}
				}
				err:=DllCall("minizip\mz_zip_reader_goto_next_entry","Ptr",uz)
			}
		} else if InStr(fn,".rar") {	; bpg xxx.rar
			if FileExist(zfn := SubStr(fn,1,-4) " bpg.zip")
				return
			rar := rar_open(fn)
			RARHeaderDataEx := Buffer(10224+A_PtrSize*3,0)
			while !HeaderResult := DllCall("unrar64\RARReadHeaderEx","Ptr",rar,"Ptr",RARHeaderDataEx)	{
				s := StrGet(RARHeaderDataEx.Ptr+4096 ,"utf-16")
				A_IconTip := fn ": " s " (" A_Index ") "
				if RegExMatch(s,"i)(.+\.)(png|jpe?g|webp|jfif|gif|bmp)$",&x) {
					FileDelete("R:\TEMP\*.*")
					dest := "R:\TEMP\i." x.2
					if rar_err(DllCall("unrar64\RARProcessFileW","Ptr",rar,"Int",2,"Ptr",0,"Ptr",StrPtr(Dest)))	; RAR_SKIP=0, RAR_TEST=1, RAR_EXTRACT=2
						continue
					if !IsSet(first)
						first:=zip_open(zfn,"w")
					if out := bpgenc(dest,"R:\TEMP\i.bpg")
						zip_add(out,x.1 "bpg")
					else zip_add(dest,s)
				} else DllCall("unrar64\RARProcessFileW","Ptr",rar,"Int",0,"Ptr",0,"Ptr",0)	; RAR_SKIP=0, RAR_TEST=1, RAR_EXTRACT=2
			}
			DllCall("unrar64\RARCloseArchive", "Ptr",rar)
		}
	} else {
		zfn := fn " bpg.zip"
		zip_open(zfn,"w")
		n:=1
		Loop Files, "*.*", "R" {	
			if A_LoopFilename = zfn
				continue
			A_IconTip := fn "\" A_LoopFilename " (" n++ ") "
			if p:=RegExMatch(A_LoopFilePath,"i)\.(png|jpe?g|webp|jfif|gif|bmp)$") {
				bpgfile := SubStr(A_LoopFilePath,1,p) "bpg"
				if out := bpgenc(A_LoopFilePath,"R:\TEMP\i.bpg") {
					zip_add(out,bpgfile)
					continue
				}
			}
			zip_add(A_LoopFilePath)
		}
	}
}

bpgenc(infile,outfile:="") {
	if !FileExist(infile) || !FileGetSize(infile)
		MsgBox infile "error"
	if !outfile
		outfile := RegExReplace(infile, "\.[^.\\]+$") ".bpg"
	if FileExist(outfile)
		FileDelete(outfile)
	tmp := A_TickCount
	wand := DllCall("Core_RL_MagickWand_.dll\NewMagickWand", "Ptr")
	fname := Buffer(StrPut(infile, "UTF-8"))
	StrPut(infile, fname, "UTF-8")
	if !DllCall("Core_RL_MagickWand_.dll\MagickReadImage", "Ptr", wand, "Ptr", fname, "Int") {
		MsgBox("ReadImage err " infile)
		return
	}
	width := DllCall("Core_RL_MagickWand_.dll\MagickGetImageWidth", "Ptr", wand, "UPtr")
	height := DllCall("Core_RL_MagickWand_.dll\MagickGetImageHeight", "Ptr", wand, "UPtr")
	if width > 1440 || height > 3088	{	; resolution of phone = 1440 x 3088
		r := min(1440/width, 3088/height)
		width := round(width*r)
		height := round(height*r)
		; filter options:
		;   UndefinedFilter = 0, PointFilter = 1,	BoxFilter = 2,		TriangleFilter = 3
		;   HermiteFilter = 4,	HannFilter = 5,	HammingFilter = 6,	BlackmanFilter = 7
		;   GaussianFilter = 8, 	QuadraticFilter = 9, CubicFilter = 10	CatromFilter = 11
		;   MitchellFilter = 12,	JincFilter = 13, 	SincFilter = 14, 	SincFastFilter = 15
		;   KaiserFilter = 16,	WelchFilter = 17, 	ParzenFilter = 18, 	BohmanFilter = 19
		;   BartlettFilter = 20,	LagrangeFilter = 21, LanczosFilter = 22, LanczosSharpFilter = 23
		;   Lanczos2Filter = 24, Lanczos2SharpFilter = 25, RobidouxFilter = 26, RobidouxSharpFilter = 27
		;   CosineFilter = 28,	SplineFilter = 29,	LanczosRadiusFilter = 30, CubicSplineFilter = 31
		DllCall("Core_RL_MagickWand_.dll\MagickResizeImage", "Ptr", wand, "UPtr", width, "UPtr", height, "Int", filter:=25, "Int")
	}
	if !DllCall("Core_RL_MagickWand_.dll\MagickWriteImage", "Ptr", wand, "AStr", "R:\TEMP\" tmp ".png", "Int")
		msgbox "WriteImage err R:\TEMP\" tmp ".png"
;		if !DllCall("Core_RL_MagickWand_.dll\MagickWriteImage", "Ptr", wand, "AStr", "R:\TEMP\" tmp ".avif", "Int")
;			msgbox "WriteImage err R:\TEMP\" tmp ".avif"
	DllCall("Core_RL_MagickWand_.dll\DestroyMagickWand", "Ptr", wand, "Ptr")
	RunWait('C:\Pub\bpg\bpgenc.exe "' tmp '.png" -o "' tmp '.bpg"',"R:\TEMP","Hide")
	FileDelete("R:\TEMP\" tmp ".png")
	FileMove("R:\TEMP\" tmp ".bpg", outfile)
	FileSetTime(FileGetTime(infile),outfile)
	return outfile
}

