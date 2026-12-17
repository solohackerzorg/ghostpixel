TITLE GhostPixel - Low-Level Steganography and Cryptographic Vault
; ============================================================================
; GhostPixel
; 32-bit x86 MASM + Irvine32
;
; Encrypts an ASCII message, packs it at 7 bits per character, and hides the
; resulting frame in the least significant bits of an uncompressed 24-bit BMP.
; Extraction reverses the process and validates a signature, length and
; checksum before displaying the recovered text.
;
; Important design points
;   * The complete BMP stays in a RAM buffer. Registers are only a sliding
;     window over that buffer; the image is never held in registers.
;   * Width must be a multiple of 4. Therefore width*3 is divisible by 12
;     and BMP scan lines have no row-padding bytes to skip.
;   * Frame layout before encryption:
;         bytes 0..3  "GHPX"
;         bytes 4..5  original message length (WORD, little-endian)
;         bytes 6..7  Fletcher-style checksum of packed plaintext (WORD)
;         bytes 8..   7-bit packed message
;   * The whole frame, including "GHPX", is encrypted. A wrong passphrase
;     therefore produces the wrong stride, wrong key stream and, with
;     overwhelming probability, a signature/checksum error instead of text.
;   * Embedding positions are start, start+stride, start+2*stride, ...
;     modulo pixelByteCount. The stride is coprime to pixelByteCount, so no
;     pixel byte is visited twice during one complete cycle.
;   * XOR + ROL is an educational cipher for this lab project. It is not a
;     replacement for AES or another production cipher.
; ============================================================================

INCLUDE Irvine32.inc

MAX_FILE_SIZE   = 399360        ; 390 KiB
MAX_MESSAGE     = 2000
MAX_PASSPHRASE  = 64
MAX_PACKED      = 1750          ; CEIL(2000 * 7 / 8)
FRAME_HEADER    = 8
MAX_FRAME       = 1758          ; 8 + 1750
SNAPSHOT_COUNT  = 32

; Packed BMP header. Alignment 1 means MASM inserts no padding, so these
; field offsets are exactly the offsets in the file.
BMPHeader STRUCT 1
    bfType          WORD  ?     ; 0  : "BM" = 4D42h
    bfSize          DWORD ?     ; 2  : complete file size
    bfReserved1     WORD  ?     ; 6
    bfReserved2     WORD  ?     ; 8
    bfOffBits       DWORD ?     ; 10 : offset of pixel data
    biSize          DWORD ?     ; 14 : DIB header size, at least 40
    biWidth         SDWORD ?    ; 18
    biHeight        SDWORD ?    ; 22 : negative means top-down rows
    biPlanes        WORD  ?     ; 26 : must be 1
    biBitCount      WORD  ?     ; 28 : must be 24
    biCompression   DWORD ?     ; 30 : 0 = BI_RGB, uncompressed
    biSizeImage     DWORD ?     ; 34 : may legally be 0 for BI_RGB
    biXPelsPerMeter SDWORD ?    ; 38
    biYPelsPerMeter SDWORD ?    ; 42
    biClrUsed       DWORD ?     ; 46
    biClrImportant  DWORD ?     ; 50
BMPHeader ENDS                  ; total = 54 bytes

.data
    ; ------------------------------------------------------------------
    ; Dashboard and general text
    ; ------------------------------------------------------------------
    strTitle        BYTE "GHOSTPIXEL  |  LSB STEGANOGRAPHY + CRYPTOGRAPHIC VAULT",0
    strSubtitle     BYTE "x86 MASM / Irvine32  |  24-bit BMP  |  XOR + ROL  |  7-bit packing",0
    strOpsTitle     BYTE " OPERATIONS ",0
    strTelTitle     BYTE " TELEMETRY ",0
    strLogTitle     BYTE " BIT-MANIPULATION LOG ",0
    strHexTitle     BYTE " HEX MEMORY MONITOR ",0
    strOp1          BYTE "[1]  Encrypt and Hide",0
    strOp2          BYTE "[2]  Extract and Decrypt",0
    strOp3          BYTE "[3]  BMP Header Inspector",0
    strOp4          BYTE "[4]  Memory Comparison (DumpMem)",0
    strOp5          BYTE "[5]  Help / Project Scope",0
    strOp0          BYTE "[0]  Exit",0
    strOpNote1      BYTE "Width multiple of 4, max 390 KiB",0
    strOpNote2      BYTE "Output: ghostpixel_output.bmp",0
    strTelFile      BYTE "File        : ",0
    strTelSize      BYTE "File size   : ",0
    strTelDim       BYTE "Dimensions  : ",0
    strTelOffset    BYTE "Pixel offset: ",0
    strTelPixels    BYTE "Pixel bytes : ",0
    strTelCapacity  BYTE "Capacity    : ",0
    strTelFrame     BYTE "Msg / frame : ",0
    strTelStride    BYTE "Start/stride: ",0
    strNone         BYTE "(none loaded)",0
    strBytes        BYTE " bytes",0
    strChars        BYTE " chars",0
    strSlash        BYTE " / ",0
    strX            BYTE " x ",0
    strProgress     BYTE "Progress",0
    strMenuPrompt   BYTE "Select an operation [0-5]: ",0
    strNoSnapshot   BYTE "No embed/extract operation yet.",0
    strBeforeShort  BYTE "Before: ",0
    strAfterShort   BYTE "After : ",0
    strBitsShort    BYTE "Bits  : ",0
    strSpace        BYTE " ",0
    strEmpty        BYTE 0

    strLogReady     BYTE "Ready. Load a 24-bit BMP to begin.",0
    strLogLoaded    BYTE "BMP signature and header validated.",0
    strLogEmbedding BYTE "Embedding encrypted frame bits...",0
    strLogExtract   BYTE "Extracting frame bits...",0
    strLogEmbedded  BYTE "Message hidden successfully.",0
    strLogOutput    BYTE "Saved as ghostpixel_output.bmp",0
    strLogExtracted BYTE "Signature and checksum verified.",0
    strLogRecovered BYTE "Original message recovered.",0

    ; ------------------------------------------------------------------
    ; Form text
    ; ------------------------------------------------------------------
    strEmbedTitle   BYTE "GHOSTPIXEL - ENCRYPT AND HIDE",0
    strExtractTitle BYTE "GHOSTPIXEL - EXTRACT AND DECRYPT",0
    strInspectTitle BYTE "GHOSTPIXEL - BMP HEADER INSPECTOR",0
    strMemoryTitle  BYTE "GHOSTPIXEL - MEMORY COMPARISON",0
    strHelpTitle    BYTE "GHOSTPIXEL - HELP / PROJECT SCOPE",0
    strSuccessTitle BYTE "GHOSTPIXEL - SUCCESS",0
    strErrorTitle   BYTE "GHOSTPIXEL - ERROR",0
    strRule         BYTE "----------------------------------------------------------------------",0
    strPromptFile   BYTE "Enter BMP filename/path: ",0
    strPromptMsg    BYTE "Enter ASCII message (1-2000 characters), then press Enter:",0
    strPromptPass   BYTE "Enter passphrase (hidden, 1-64 characters): ",0
    strPressKey     BYTE "Press any key to return to the dashboard...",0
    strOutputName   BYTE "ghostpixel_output.bmp",0

    strHdrSignature BYTE "Signature              : BM (4D42h)",0
    strHdrFileSize  BYTE "Header file size       : ",0
    strHdrDibSize   BYTE "DIB header size        : ",0
    strHdrWidth     BYTE "Width                  : ",0
    strHdrHeight    BYTE "Height                 : ",0
    strHdrPlanes    BYTE "Colour planes          : ",0
    strHdrBpp       BYTE "Bits per pixel         : ",0
    strHdrCompress  BYTE "Compression (0 = RGB)  : ",0
    strHdrOffset    BYTE "Pixel data offset      : ",0
    strHdrPixelBytes BYTE "Computed pixel bytes   : ",0
    strHdrCapacity  BYTE "Theoretical capacity   : ",0
    strHdrUsable    BYTE "Usable capacity (cap)  : ",0
    strHdrNoPadding BYTE "Width is a multiple of 4, so BMP rows have no padding bytes.",0

    strCapTitle     BYTE "Capacity check (before any pixel is changed):",0
    strCapMessage   BYTE "  Message characters   : ",0
    strCapPacked    BYTE "  Packed bytes         : ",0
    strCapNeeded    BYTE "  Frame bytes needed   : ",0
    strCapAvailable BYTE "  Frame bytes available: ",0
    strCapBitsNeed  BYTE "  Pixel bytes needed   : ",0
    strCapBitsAvail BYTE "  Pixel bytes available: ",0

    strDoneEmbed1   BYTE "The encrypted message is hidden in ghostpixel_output.bmp",0
    strDoneEmbed2   BYTE "The original input file was not modified.",0
    strDoneMsgLen   BYTE "Message characters     : ",0
    strDonePacked   BYTE "Packed bytes           : ",0
    strDoneFrame    BYTE "Encrypted frame bytes  : ",0
    strDoneBits     BYTE "Pixel bytes touched    : ",0
    strDoneUsed     BYTE "Pixel capacity used    : ",0
    strPercent      BYTE "%",0
    strDoneMaxChange BYTE "Each touched pixel byte changed by at most +/-1.",0
    strDoneDumpHint BYTE "Use menu option 4 for the DumpMem before/after comparison.",0

    strDoneExtract1 BYTE "Recovered message:",0
    strDoneExtract2 BYTE "GHPX signature, length field and checksum all verified.",0

    strMemBefore    BYTE "First 32 target pixel bytes BEFORE the operation:",0
    strMemAfter     BYTE "First 32 target pixel bytes AFTER the operation:",0
    strMemBits      BYTE "Hidden/extracted bits at those positions:",0
    strMemExplain1  BYTE "Only bit 0 can change:  newByte = (oldByte AND 0FEh) OR hiddenBit.",0
    strMemExplain2  BYTE "That is why every changed byte differs by at most +/-1.",0
    strMemNone      BYTE "Run Encrypt and Hide or Extract and Decrypt first.",0

    strHexBit       BYTE "Bit       : ",0
    strHexPosition  BYTE "Pixel pos : ",0
    strHexBefore    BYTE "Before    : ",0
    strHexAfter     BYTE "  After: ",0
    strHexHidden    BYTE "Hidden bit: ",0

    strHelp1 BYTE "IN SCOPE",0
    strHelp2 BYTE "  Uncompressed 24-bit BMP, width multiple of 4, file up to 390 KiB.",0
    strHelp3 BYTE "  ASCII messages from 1 to 2000 characters.",0
    strHelp4 BYTE "  7-bit packing, DJB2 passphrase hash, XOR + ROL/ROR cipher.",0
    strHelp5 BYTE "  Passphrase-derived start and coprime stride LSB embedding.",0
    strHelp6 BYTE "  Capacity check before embedding; output is a new BMP file.",0
    strHelp7 BYTE "OUT OF SCOPE",0
    strHelp8 BYTE "  JPEG/PNG/other BMP formats, AES/RSA, hiding files, GUI/mouse.",0
    strHelp9 BYTE "  Resistance to steganalysis and splitting across images.",0
    strHelp10 BYTE "HOW TO DEMONSTRATE",0
    strHelp11 BYTE "  1. Inspect sample_input.bmp with option 3.",0
    strHelp12 BYTE "  2. Hide a message with option 1 and remember the passphrase.",0
    strHelp13 BYTE "  3. Extract ghostpixel_output.bmp with option 2.",0
    strHelp14 BYTE "  4. Try a wrong passphrase and the clean sample: both must error.",0
    strHelp15 BYTE "  5. Open option 4 to show DumpMem before/after bytes.",0
    strGoodbye BYTE "GhostPixel closed. Passphrase material was wiped from RAM.",0

    ; ------------------------------------------------------------------
    ; Error text. Procedures set errorPtr and return with CF = 1.
    ; ------------------------------------------------------------------
    errEmptyFilename BYTE "Filename cannot be empty.",0
    errOpenFile      BYTE "Could not open that BMP file. Check the name and path.",0
    errReadFile      BYTE "Windows reported an error while reading the file.",0
    errFileTooLarge  BYTE "File is larger than the 390 KiB project limit.",0
    errFileTooSmall  BYTE "File is too small to contain a complete BMP header.",0
    errBadSignature  BYTE "Invalid BMP: the BM signature (4D42h) was not found.",0
    errBadFileSize   BYTE "Invalid BMP: header file-size field does not match the file.",0
    errBadDibSize    BYTE "Unsupported BMP: DIB header is smaller than 40 bytes.",0
    errBadPlanes     BYTE "Unsupported BMP: colour planes must be 1.",0
    errBadBpp        BYTE "Unsupported BMP: only 24-bit BMP images are accepted.",0
    errCompressed    BYTE "Unsupported BMP: compressed BMP data is not accepted.",0
    errBadWidth      BYTE "Unsupported BMP: width must be positive and a multiple of 4.",0
    errBadHeight     BYTE "Unsupported BMP: height cannot be zero.",0
    errBadOffset     BYTE "Invalid BMP: pixel-data offset is outside the file.",0
    errPixelData     BYTE "Invalid BMP: pixel data extends beyond the end of the file.",0
    errOutputAsInput BYTE "Do not embed into ghostpixel_output.bmp itself; rename the input first.",0
    errEmptyMessage  BYTE "Message cannot be empty.",0
    errEmptyPass     BYTE "Passphrase cannot be empty.",0
    errCapacity      BYTE "Message is too long for this image. Nothing was embedded or written.",0
    errCreateOutput  BYTE "Could not create ghostpixel_output.bmp.",0
    errWriteOutput   BYTE "Could not write the complete output BMP.",0
    errNoMessage     BYTE "Wrong passphrase, or this image contains no GhostPixel message.",0
    errBadLength     BYTE "Wrong passphrase, or the hidden length field is invalid.",0
    errBadChecksum   BYTE "Hidden data failed its checksum. Wrong passphrase or damaged image.",0
    errBadText       BYTE "Recovered data is not printable ASCII text.",0
    errStride        BYTE "Could not derive a valid embedding stride for this image.",0

    ALIGN 4
    ; ------------------------------------------------------------------
    ; Runtime state
    ; ------------------------------------------------------------------
    fileHandle      DWORD 0
    fileBytes       DWORD 0
    imageWidth      SDWORD 0
    imageHeight     SDWORD 0
    absHeight       DWORD 0
    pixelOffset     DWORD 0
    pixelBytes      DWORD 0
    capacityBytes   DWORD 0
    capacityChars   DWORD 0
    usableChars     DWORD 0

    messageLen      DWORD 0
    packedLen       DWORD 0
    frameLen        DWORD 0
    frameBits       DWORD 0
    frameChecksum   DWORD 0

    passLen         DWORD 0
    passHash        DWORD 0
    encState        DWORD 0
    encIndex        DWORD 0

    startPos        DWORD 0
    strideStep      DWORD 0
    candidateStep   DWORD 0
    currentPos      DWORD 0
    progressPercent DWORD 0
    progressTotalBits DWORD 0
    totalTouchedBits DWORD 0

    bitLoopIndex    DWORD 0
    bitLoopTotal    DWORD 0
    extractOffset   DWORD 0
    extractCount    DWORD 0
    hexIndex        DWORD 0
    hexTotal        DWORD 0
    hexPosition     DWORD 0
    hexBefore       DWORD 0
    hexAfter        DWORD 0
    hexBit          DWORD 0

    errorPtr        DWORD 0
    logPtr1         DWORD OFFSET strLogReady
    logPtr2         DWORD OFFSET strEmpty
    logPtr3         DWORD OFFSET strEmpty

    boxRow          BYTE 0
    boxCol          BYTE 0
    boxWidth        BYTE 0
    boxHeight       BYTE 0
    ALIGN 4
    boxTitle        DWORD 0

    fileLoaded      BYTE 0
    snapAvailable   BYTE 0
    extraByte       BYTE 0

.data?
    imageBuffer     BYTE MAX_FILE_SIZE DUP(?)
    filenameBuffer  BYTE 261 DUP(?)
    messageBuffer   BYTE MAX_MESSAGE + 1 DUP(?)
    packedBuffer    BYTE MAX_PACKED DUP(?)
    frameBuffer     BYTE MAX_FRAME DUP(?)
    passBuffer      BYTE MAX_PASSPHRASE + 1 DUP(?)
    beforeSnap      BYTE SNAPSHOT_COUNT DUP(?)
    afterSnap       BYTE SNAPSHOT_COUNT DUP(?)
    hiddenSnap      BYTE SNAPSHOT_COUNT DUP(?)

.code

; ============================================================================
; Entry point and dashboard dispatch
; ============================================================================
main PROC
    call SetGreenTheme

MenuLoop:
    call DrawDashboard

MenuKeyLoop:
    call ReadKey                ; ZF = 1 when no key is waiting
    jz   MenuKeyLoop
    cmp  al,'1'
    je   MenuEmbed
    cmp  al,'2'
    je   MenuExtract
    cmp  al,'3'
    je   MenuInspect
    cmp  al,'4'
    je   MenuMemory
    cmp  al,'5'
    je   MenuHelp
    cmp  al,'0'
    je   MenuExit
    cmp  al,27                  ; Esc
    je   MenuExit
    jmp  MenuKeyLoop

MenuEmbed:
    call EmbedOperation
    jmp  MenuLoop
MenuExtract:
    call ExtractOperation
    jmp  MenuLoop
MenuInspect:
    call InspectOperation
    jmp  MenuLoop
MenuMemory:
    call MemoryComparison
    jmp  MenuLoop
MenuHelp:
    call HelpOperation
    jmp  MenuLoop

MenuExit:
    call WipeSecrets
    call Clrscr
    mov  edx,OFFSET strGoodbye
    call WriteString
    call Crlf
    exit
main ENDP

SetGreenTheme PROC USES eax
    mov  eax,lightGreen + (black * 16)
    call SetTextColor
    ret
SetGreenTheme ENDP

SetBrightTheme PROC USES eax
    mov  eax,white + (black * 16)
    call SetTextColor
    ret
SetBrightTheme ENDP

; ----------------------------------------------------------------------------
; DrawDashboard
; Four panels on an 80 x 25 console:
;   operations | telemetry
;   log        | hex monitor
; A progress bar and menu prompt sit below the panels.
; ----------------------------------------------------------------------------
DrawDashboard PROC USES eax ebx ecx edx esi edi
    call SetGreenTheme
    call Clrscr

    mov  dh,0
    mov  dl,2
    mov  edx,OFFSET strTitle
    call WriteAt
    mov  dh,1
    mov  dl,2
    mov  edx,OFFSET strSubtitle
    call WriteAt

    ; Operations panel: row 2, col 0, 38 x 10
    mov  boxRow,2
    mov  boxCol,0
    mov  boxWidth,38
    mov  boxHeight,10
    mov  boxTitle,OFFSET strOpsTitle
    call DrawBox

    ; Telemetry panel: row 2, col 40, 40 x 10
    mov  boxRow,2
    mov  boxCol,40
    mov  boxWidth,40
    mov  boxHeight,10
    mov  boxTitle,OFFSET strTelTitle
    call DrawBox

    ; Log panel: row 12, col 0, 38 x 6
    mov  boxRow,12
    mov  boxCol,0
    mov  boxWidth,38
    mov  boxHeight,6
    mov  boxTitle,OFFSET strLogTitle
    call DrawBox

    ; Hex panel: row 12, col 40, 40 x 6
    mov  boxRow,12
    mov  boxCol,40
    mov  boxWidth,40
    mov  boxHeight,6
    mov  boxTitle,OFFSET strHexTitle
    call DrawBox

    ; Operations text
    mov  dh,3
    mov  dl,2
    mov  edx,OFFSET strOp1
    call WriteAt
    mov  dh,4
    mov  dl,2
    mov  edx,OFFSET strOp2
    call WriteAt
    mov  dh,5
    mov  dl,2
    mov  edx,OFFSET strOp3
    call WriteAt
    mov  dh,6
    mov  dl,2
    mov  edx,OFFSET strOp4
    call WriteAt
    mov  dh,7
    mov  dl,2
    mov  edx,OFFSET strOp5
    call WriteAt
    mov  dh,8
    mov  dl,2
    mov  edx,OFFSET strOp0
    call WriteAt
    mov  dh,9
    mov  dl,2
    mov  edx,OFFSET strOpNote1
    call WriteAt
    mov  dh,10
    mov  dl,2
    mov  edx,OFFSET strOpNote2
    call WriteAt

    ; Telemetry text
    mov  dh,3
    mov  dl,42
    mov  edx,OFFSET strTelFile
    call WriteAt
    cmp  fileLoaded,0
    je   DashNoFile
    mov  edx,OFFSET filenameBuffer
    mov  ecx,22
    call WriteTruncated
    jmp  DashFileDone
DashNoFile:
    mov  edx,OFFSET strNone
    call WriteString
DashFileDone:

    mov  dh,4
    mov  dl,42
    mov  edx,OFFSET strTelSize
    call WriteAt
    mov  eax,fileBytes
    call WriteDec
    mov  edx,OFFSET strBytes
    call WriteString

    mov  dh,5
    mov  dl,42
    mov  edx,OFFSET strTelDim
    call WriteAt
    mov  eax,imageWidth
    call WriteInt
    mov  edx,OFFSET strX
    call WriteString
    mov  eax,imageHeight
    call WriteInt

    mov  dh,6
    mov  dl,42
    mov  edx,OFFSET strTelOffset
    call WriteAt
    mov  eax,pixelOffset
    call WriteDec

    mov  dh,7
    mov  dl,42
    mov  edx,OFFSET strTelPixels
    call WriteAt
    mov  eax,pixelBytes
    call WriteDec

    mov  dh,8
    mov  dl,42
    mov  edx,OFFSET strTelCapacity
    call WriteAt
    mov  eax,usableChars
    call WriteDec
    mov  edx,OFFSET strChars
    call WriteString

    mov  dh,9
    mov  dl,42
    mov  edx,OFFSET strTelFrame
    call WriteAt
    mov  eax,messageLen
    call WriteDec
    mov  edx,OFFSET strSlash
    call WriteString
    mov  eax,frameLen
    call WriteDec
    mov  edx,OFFSET strBytes
    call WriteString

    mov  dh,10
    mov  dl,42
    mov  edx,OFFSET strTelStride
    call WriteAt
    mov  eax,startPos
    call WriteDec
    mov  edx,OFFSET strSlash
    call WriteString
    mov  eax,strideStep
    call WriteDec

    ; Log text
    mov  dh,13
    mov  dl,2
    mov  edx,logPtr1
    call WriteAt
    mov  dh,14
    mov  dl,2
    mov  edx,logPtr2
    call WriteAt
    mov  dh,15
    mov  dl,2
    mov  edx,logPtr3
    call WriteAt

    ; Hex snapshot summary, or a placeholder before the first operation
    cmp  snapAvailable,0
    je   DashNoSnap
    mov  dh,13
    mov  dl,42
    mov  edx,OFFSET strBeforeShort
    call WriteAt
    mov  esi,OFFSET beforeSnap
    mov  ecx,8
    call WriteHexBytes
    mov  dh,14
    mov  dl,42
    mov  edx,OFFSET strAfterShort
    call WriteAt
    mov  esi,OFFSET afterSnap
    mov  ecx,8
    call WriteHexBytes
    mov  dh,15
    mov  dl,42
    mov  edx,OFFSET strBitsShort
    call WriteAt
    mov  esi,OFFSET hiddenSnap
    mov  ecx,16
    call WriteBitBytes
    jmp  DashSnapDone
DashNoSnap:
    mov  dh,13
    mov  dl,42
    mov  edx,OFFSET strNoSnapshot
    call WriteAt
DashSnapDone:

    mov  dh,19
    mov  dl,2
    mov  edx,OFFSET strProgress
    call WriteAt
    call DrawProgressBar

    mov  dh,22
    mov  dl,2
    mov  edx,OFFSET strMenuPrompt
    call WriteAt
    ret
DrawDashboard ENDP

; DrawBox uses boxRow/boxCol/boxWidth/boxHeight/boxTitle.
DrawBox PROC USES eax ebx ecx edx esi edi
    ; Top and bottom edges
    movzx esi,boxRow
    movzx edi,boxCol
    movzx ecx,boxWidth
    mov  al,'-'
    call DrawHorizontal

    movzx esi,boxRow
    movzx eax,boxHeight
    add  esi,eax
    dec  esi
    movzx edi,boxCol
    movzx ecx,boxWidth
    mov  al,'-'
    call DrawHorizontal

    ; Left and right edges
    movzx esi,boxRow
    movzx edi,boxCol
    movzx ecx,boxHeight
    mov  al,'|'
    call DrawVertical

    movzx esi,boxRow
    movzx edi,boxCol
    movzx eax,boxWidth
    add  edi,eax
    dec  edi
    movzx ecx,boxHeight
    mov  al,'|'
    call DrawVertical

    ; Corners
    movzx esi,boxRow
    movzx edi,boxCol
    call GotoRowCol
    mov  al,'+'
    call WriteChar

    movzx esi,boxRow
    movzx edi,boxCol
    movzx eax,boxWidth
    add  edi,eax
    dec  edi
    call GotoRowCol
    mov  al,'+'
    call WriteChar

    movzx esi,boxRow
    movzx eax,boxHeight
    add  esi,eax
    dec  esi
    movzx edi,boxCol
    call GotoRowCol
    mov  al,'+'
    call WriteChar

    movzx esi,boxRow
    movzx eax,boxHeight
    add  esi,eax
    dec  esi
    movzx edi,boxCol
    movzx eax,boxWidth
    add  edi,eax
    dec  edi
    call GotoRowCol
    mov  al,'+'
    call WriteChar

    ; Title overwrites part of the top edge
    mov  dh,boxRow
    mov  dl,boxCol
    add  dl,2
    mov  edx,boxTitle
    call WriteAt
    ret
DrawBox ENDP

; Receives ESI = row, EDI = column. Preserves the caller's registers.
GotoRowCol PROC
    push eax
    push edx
    mov  eax,esi
    mov  dh,al
    mov  eax,edi
    mov  dl,al
    call Gotoxy
    pop  edx
    pop  eax
    ret
GotoRowCol ENDP

; Receives ESI = row, EDI = column, ECX = count, AL = character.
DrawHorizontal PROC
DrawHLoop:
    cmp  ecx,0
    je   DrawHDone
    pushad
    call GotoRowCol
    call WriteChar
    popad
    inc  edi
    dec  ecx
    jmp  DrawHLoop
DrawHDone:
    ret
DrawHorizontal ENDP

; Receives ESI = row, EDI = column, ECX = count, AL = character.
DrawVertical PROC
DrawVLoop:
    cmp  ecx,0
    je   DrawVDone
    pushad
    call GotoRowCol
    call WriteChar
    popad
    inc  esi
    dec  ecx
    jmp  DrawVLoop
DrawVDone:
    ret
DrawVertical ENDP

; Receives DH = row, DL = column, EDX = string offset.
WriteAt PROC
    push edx
    call Gotoxy
    pop  edx
    call WriteString
    ret
WriteAt ENDP

; Receives EDX = string offset, ECX = maximum characters to display.
WriteTruncated PROC USES eax ecx esi
    mov  esi,edx
WriteTruncLoop:
    cmp  ecx,0
    je   WriteTruncDone
    cmp  BYTE PTR [esi],0
    je   WriteTruncDone
    push ecx
    push esi
    mov  al,[esi]
    call WriteChar
    pop  esi
    pop  ecx
    inc  esi
    dec  ecx
    jmp  WriteTruncLoop
WriteTruncDone:
    ret
WriteTruncated ENDP

; Receives ESI = byte array, ECX = count. Prints two hex digits per byte.
WriteHexBytes PROC USES eax ebx ecx esi
WriteHexLoop:
    cmp  ecx,0
    je   WriteHexDone
    push ecx
    push esi
    movzx eax,BYTE PTR [esi]
    mov  ebx,1
    call WriteHexB
    mov  al,' '
    call WriteChar
    pop  esi
    pop  ecx
    inc  esi
    dec  ecx
    jmp  WriteHexLoop
WriteHexDone:
    ret
WriteHexBytes ENDP

; Receives ESI = array of 0/1 bytes, ECX = count.
WriteBitBytes PROC USES eax ecx esi
WriteBitLoop:
    cmp  ecx,0
    je   WriteBitDone
    push ecx
    push esi
    mov  al,[esi]
    add  al,'0'
    call WriteChar
    pop  esi
    pop  ecx
    inc  esi
    dec  ecx
    jmp  WriteBitLoop
WriteBitDone:
    ret
WriteBitBytes ENDP

; Draws a 50-cell progress bar at row 20 from progressPercent (0-100).
DrawProgressBar PROC USES eax ebx ecx edx
    mov  dh,20
    mov  dl,2
    call Gotoxy
    mov  al,'['
    call WriteChar

    mov  eax,progressPercent
    cmp  eax,100
    jbe  ProgressRangeOk
    mov  eax,100
ProgressRangeOk:
    shr  eax,1                  ; filled cells = percent / 2
    mov  ebx,eax
    mov  ecx,0
ProgressCellLoop:
    cmp  ecx,50
    jae  ProgressCellsDone
    push ebx
    push ecx
    cmp  ecx,ebx
    jae  ProgressEmptyCell
    mov  al,'#'
    jmp  ProgressWriteCell
ProgressEmptyCell:
    mov  al,'-'
ProgressWriteCell:
    call WriteChar
    pop  ecx
    pop  ebx
    inc  ecx
    jmp  ProgressCellLoop
ProgressCellsDone:
    mov  al,']'
    call WriteChar
    mov  al,' '
    call WriteChar
    mov  eax,progressPercent
    cmp  eax,100
    jbe  ProgressTextOk
    mov  eax,100
ProgressTextOk:
    call WriteDec
    mov  edx,OFFSET strPercent
    call WriteString
    mov  edx,OFFSET strSpace
    call WriteString
    ret
DrawProgressBar ENDP

; Receives DH = row, DL = column, ECX = width.
ClearLine PROC USES eax ecx edx
    call Gotoxy
    mov  al,' '
ClearLineLoop:
    cmp  ecx,0
    je   ClearLineDone
    push ecx
    call WriteChar
    pop  ecx
    dec  ecx
    jmp  ClearLineLoop
ClearLineDone:
    ret
ClearLine ENDP

; Live hex monitor update, called periodically during embed/extract.
UpdateHexMonitor PROC USES eax ebx ecx edx
    mov  dh,13
    mov  dl,42
    mov  ecx,36
    call ClearLine
    mov  dh,14
    mov  dl,42
    mov  ecx,36
    call ClearLine
    mov  dh,15
    mov  dl,42
    mov  ecx,36
    call ClearLine
    mov  dh,16
    mov  dl,42
    mov  ecx,36
    call ClearLine

    mov  dh,13
    mov  dl,42
    mov  edx,OFFSET strHexBit
    call WriteAt
    mov  eax,hexIndex
    call WriteDec
    mov  edx,OFFSET strSlash
    call WriteString
    mov  eax,hexTotal
    call WriteDec

    mov  dh,14
    mov  dl,42
    mov  edx,OFFSET strHexPosition
    call WriteAt
    mov  eax,hexPosition
    call WriteDec

    mov  dh,15
    mov  dl,42
    mov  edx,OFFSET strHexBefore
    call WriteAt
    mov  eax,hexBefore
    mov  ebx,1
    call WriteHexB
    mov  edx,OFFSET strHexAfter
    call WriteString
    mov  eax,hexAfter
    mov  ebx,1
    call WriteHexB

    mov  dh,16
    mov  dl,42
    mov  edx,OFFSET strHexHidden
    call WriteAt
    mov  eax,hexBit
    call WriteDec
    ret
UpdateHexMonitor ENDP

; Receives EDX = form title.
FormHeader PROC
    push edx
    call SetGreenTheme
    call Clrscr
    pop  edx
    call WriteString
    call Crlf
    mov  edx,OFFSET strRule
    call WriteString
    call Crlf
    call Crlf
    ret
FormHeader ENDP

PauseScreen PROC USES eax edx
    call Crlf
    mov  edx,OFFSET strPressKey
    call WriteString
    call ReadChar
    ret
PauseScreen ENDP

; Receives EDX = label, EAX = unsigned value. Prints label, value, newline.
PrintLabelDec PROC
    push eax
    call WriteString
    pop  eax
    call WriteDec
    call Crlf
    ret
PrintLabelDec ENDP

; Receives EDX = label, EAX = signed value.
PrintLabelSigned PROC
    push eax
    call WriteString
    pop  eax
    call WriteInt
    call Crlf
    ret
PrintLabelSigned ENDP

; Sets errorPtr from EDX and returns CF = 1 to the caller.
SetError PROC
    mov  errorPtr,edx
    stc
    ret
SetError ENDP

ShowOperationError PROC USES edx
    mov  edx,OFFSET strErrorTitle
    call FormHeader
    cmp  errorPtr,0
    je   ShowErrorPause
    mov  edx,errorPtr
    mov  logPtr1,edx
    mov  logPtr2,OFFSET strEmpty
    mov  logPtr3,OFFSET strEmpty
    call WriteString
    call Crlf
ShowErrorPause:
    call PauseScreen
    ret
ShowOperationError ENDP

; Receives EDI = buffer, ECX = byte count.
ZeroBuffer PROC USES eax ecx edi
    xor  eax,eax
    cld
    rep  stosb
    ret
ZeroBuffer ENDP

ResetSnapshot PROC USES ecx edi
    mov  snapAvailable,0
    mov  edi,OFFSET beforeSnap
    mov  ecx,SNAPSHOT_COUNT
    call ZeroBuffer
    mov  edi,OFFSET afterSnap
    mov  ecx,SNAPSHOT_COUNT
    call ZeroBuffer
    mov  edi,OFFSET hiddenSnap
    mov  ecx,SNAPSHOT_COUNT
    call ZeroBuffer
    ret
ResetSnapshot ENDP

WipeSecrets PROC USES ecx edi
    mov  edi,OFFSET passBuffer
    mov  ecx,MAX_PASSPHRASE + 1
    call ZeroBuffer
    mov  passLen,0
    mov  passHash,0
    mov  encState,0
    ret
WipeSecrets ENDP

; ============================================================================
; File loading and BMP validation
; ============================================================================
PromptFilename PROC USES eax ecx edx
    mov  edx,OFFSET strPromptFile
    call WriteString
    mov  edx,OFFSET filenameBuffer
    mov  ecx,260
    call ReadString             ; EAX = characters read
    cmp  eax,0
    jne  PromptFileOk
    mov  edx,OFFSET errEmptyFilename
    call SetError
    ret
PromptFileOk:
    clc
    ret
PromptFilename ENDP

; Rejects using the fixed output filename as the embedding input. Comparison
; is case-insensitive because Windows filenames are case-insensitive.
CheckOutputName PROC USES eax ebx ecx edx esi edi
    mov  esi,OFFSET filenameBuffer
    mov  edi,OFFSET strOutputName
CheckNameLoop:
    movzx eax,BYTE PTR [esi]
    movzx ebx,BYTE PTR [edi]
    cmp  eax,'A'
    jb   CheckNameLower1
    cmp  eax,'Z'
    ja   CheckNameLower1
    add  eax,32
CheckNameLower1:
    cmp  ebx,'A'
    jb   CheckNameCompare
    cmp  ebx,'Z'
    ja   CheckNameCompare
    add  ebx,32
CheckNameCompare:
    cmp  eax,ebx
    jne  CheckNameDifferent
    cmp  eax,0
    je   CheckNameSame
    inc  esi
    inc  edi
    jmp  CheckNameLoop
CheckNameDifferent:
    clc
    ret
CheckNameSame:
    mov  edx,OFFSET errOutputAsInput
    call SetError
    ret
CheckOutputName ENDP

; Loads filenameBuffer into imageBuffer, then validates the BMP.
; Returns CF = 1 and errorPtr set on failure.
LoadBMPFile PROC USES eax ebx ecx edx esi edi
    mov  fileLoaded,0
    mov  edx,OFFSET filenameBuffer
    call OpenInputFile
    cmp  eax,INVALID_HANDLE_VALUE
    jne  LoadOpenOk
    mov  edx,OFFSET errOpenFile
    call SetError
    ret
LoadOpenOk:
    mov  fileHandle,eax
    mov  ecx,MAX_FILE_SIZE
    mov  edx,OFFSET imageBuffer
    call ReadFromFile           ; EAX = bytes read, CF = error
    jc   LoadReadError
    mov  fileBytes,eax
    cmp  eax,MAX_FILE_SIZE
    jne  LoadCloseAndValidate

    ; A full buffer may mean exactly 390 KiB, or a larger file. Probe one
    ; more byte so an oversized file is rejected instead of truncated.
    mov  eax,fileHandle
    mov  ecx,1
    mov  edx,OFFSET extraByte
    call ReadFromFile
    jc   LoadReadError
    cmp  eax,0
    je   LoadCloseAndValidate
    mov  eax,fileHandle
    call CloseFile
    mov  edx,OFFSET errFileTooLarge
    call SetError
    ret

LoadReadError:
    mov  eax,fileHandle
    call CloseFile
    mov  edx,OFFSET errReadFile
    call SetError
    ret

LoadCloseAndValidate:
    mov  eax,fileHandle
    call CloseFile
    call ValidateBMP
    ret
LoadBMPFile ENDP

ValidateBMP PROC USES eax ebx ecx edx esi edi
    mov  fileLoaded,0
    cmp  fileBytes,54
    jae  ValidateSizeOk
    mov  edx,OFFSET errFileTooSmall
    call SetError
    ret
ValidateSizeOk:
    mov  esi,OFFSET imageBuffer

    cmp  (BMPHeader PTR [esi]).bfType,4D42h
    je   ValidateSignatureOk
    mov  edx,OFFSET errBadSignature
    call SetError
    ret
ValidateSignatureOk:

    mov  eax,(BMPHeader PTR [esi]).bfSize
    cmp  eax,fileBytes
    je   ValidateFileSizeOk
    mov  edx,OFFSET errBadFileSize
    call SetError
    ret
ValidateFileSizeOk:

    cmp  (BMPHeader PTR [esi]).biSize,40
    jae  ValidateDibOk
    mov  edx,OFFSET errBadDibSize
    call SetError
    ret
ValidateDibOk:

    cmp  (BMPHeader PTR [esi]).biPlanes,1
    je   ValidatePlanesOk
    mov  edx,OFFSET errBadPlanes
    call SetError
    ret
ValidatePlanesOk:

    cmp  (BMPHeader PTR [esi]).biBitCount,24
    je   ValidateBppOk
    mov  edx,OFFSET errBadBpp
    call SetError
    ret
ValidateBppOk:

    cmp  (BMPHeader PTR [esi]).biCompression,0
    je   ValidateCompressionOk
    mov  edx,OFFSET errCompressed
    call SetError
    ret
ValidateCompressionOk:

    mov  eax,(BMPHeader PTR [esi]).biWidth
    cmp  eax,0
    jle  ValidateBadWidth
    test eax,3                  ; width must be a multiple of 4
    jnz  ValidateBadWidth
    mov  imageWidth,eax
    jmp  ValidateWidthOk
ValidateBadWidth:
    mov  edx,OFFSET errBadWidth
    call SetError
    ret
ValidateWidthOk:

    mov  eax,(BMPHeader PTR [esi]).biHeight
    cmp  eax,0
    jne  ValidateHeightNonZero
    mov  edx,OFFSET errBadHeight
    call SetError
    ret
ValidateHeightNonZero:
    mov  imageHeight,eax
    cmp  eax,0
    jg   ValidateHeightPositive
    neg  eax                    ; top-down BMP: use absolute row count
ValidateHeightPositive:
    mov  absHeight,eax

    mov  eax,(BMPHeader PTR [esi]).bfOffBits
    cmp  eax,54
    jb   ValidateBadOffset
    cmp  eax,fileBytes
    jae  ValidateBadOffset
    mov  pixelOffset,eax
    jmp  ValidateOffsetOk
ValidateBadOffset:
    mov  edx,OFFSET errBadOffset
    call SetError
    ret
ValidateOffsetOk:

    ; Overflow-safe pixel-size check. First derive how many whole pixels
    ; could fit in the bytes actually present, then compare dimensions
    ; against that bound before multiplying width * height * 3.
    mov  eax,fileBytes
    sub  eax,pixelOffset
    xor  edx,edx
    mov  ecx,3
    div  ecx                    ; EAX = maximum possible pixel count
    mov  ebx,eax
    cmp  imageWidth,ebx
    ja   ValidatePixelOverflow
    xor  edx,edx
    div  imageWidth   ; EAX = maximum possible height
    cmp  absHeight,eax
    ja   ValidatePixelOverflow

    mov  eax,imageWidth
    mul  absHeight              ; EAX = pixel count, already bounded
    mov  ecx,3
    mul  ecx                    ; EAX = pixel byte count
    mov  pixelBytes,eax

    mov  eax,pixelOffset
    add  eax,pixelBytes
    cmp  eax,fileBytes
    jbe  ValidatePixelRangeOk
ValidatePixelOverflow:
    mov  edx,OFFSET errPixelData
    call SetError
    ret
ValidatePixelRangeOk:

    mov  eax,pixelBytes
    shr  eax,3                  ; one hidden bit per pixel byte
    mov  capacityBytes,eax

    cmp  eax,FRAME_HEADER
    ja   ValidateCapacityPositive
    mov  capacityChars,0
    jmp  ValidateUsable
ValidateCapacityPositive:
    sub  eax,FRAME_HEADER
    shl  eax,3                  ; available frame bits after the header
    xor  edx,edx
    mov  ecx,7                  ; seven bits per packed character
    div  ecx
    mov  capacityChars,eax
ValidateUsable:
    mov  eax,capacityChars
    cmp  eax,MAX_MESSAGE
    jbe  ValidateUsableOk
    mov  eax,MAX_MESSAGE
ValidateUsableOk:
    mov  usableChars,eax
    mov  fileLoaded,1
    mov  logPtr1,OFFSET strLogLoaded
    mov  logPtr2,OFFSET strEmpty
    mov  logPtr3,OFFSET strEmpty
    clc
    ret
ValidateBMP ENDP

DisplayBMPHeader PROC USES eax edx esi
    mov  edx,OFFSET strHdrSignature
    call WriteString
    call Crlf

    mov  esi,OFFSET imageBuffer
    mov  eax,(BMPHeader PTR [esi]).bfSize
    mov  edx,OFFSET strHdrFileSize
    call PrintLabelDec

    mov  esi,OFFSET imageBuffer
    mov  eax,(BMPHeader PTR [esi]).biSize
    mov  edx,OFFSET strHdrDibSize
    call PrintLabelDec

    mov  eax,imageWidth
    mov  edx,OFFSET strHdrWidth
    call PrintLabelSigned

    mov  eax,imageHeight
    mov  edx,OFFSET strHdrHeight
    call PrintLabelSigned

    mov  esi,OFFSET imageBuffer
    movzx eax,(BMPHeader PTR [esi]).biPlanes
    mov  edx,OFFSET strHdrPlanes
    call PrintLabelDec

    mov  esi,OFFSET imageBuffer
    movzx eax,(BMPHeader PTR [esi]).biBitCount
    mov  edx,OFFSET strHdrBpp
    call PrintLabelDec

    mov  esi,OFFSET imageBuffer
    mov  eax,(BMPHeader PTR [esi]).biCompression
    mov  edx,OFFSET strHdrCompress
    call PrintLabelDec

    mov  eax,pixelOffset
    mov  edx,OFFSET strHdrOffset
    call PrintLabelDec

    mov  eax,pixelBytes
    mov  edx,OFFSET strHdrPixelBytes
    call PrintLabelDec

    mov  eax,capacityChars
    mov  edx,OFFSET strHdrCapacity
    call PrintLabelDec

    mov  eax,usableChars
    mov  edx,OFFSET strHdrUsable
    call PrintLabelDec

    mov  edx,OFFSET strHdrNoPadding
    call WriteString
    call Crlf
    call Crlf
    ret
DisplayBMPHeader ENDP

SaveOutputFile PROC USES eax ecx edx
    mov  edx,OFFSET strOutputName
    call CreateOutputFile
    cmp  eax,INVALID_HANDLE_VALUE
    jne  SaveCreateOk
    mov  edx,OFFSET errCreateOutput
    call SetError
    ret
SaveCreateOk:
    mov  fileHandle,eax
    mov  ecx,fileBytes
    mov  edx,OFFSET imageBuffer
    call WriteToFile            ; EAX = bytes written, CF = error
    jc   SaveWriteError
    cmp  eax,fileBytes
    jne  SaveWriteError
    mov  eax,fileHandle
    call CloseFile
    clc
    ret
SaveWriteError:
    mov  eax,fileHandle
    call CloseFile
    mov  edx,OFFSET errWriteOutput
    call SetError
    ret
SaveOutputFile ENDP

; ============================================================================
; Message and passphrase input
; ============================================================================
; Custom character loop: printable ASCII only, visible echo, backspace works,
; and characters beyond 2000 are ignored until Enter instead of leaking into
; the next prompt.
ReadMessageCustom PROC USES eax ebx ecx edx esi
    mov  edx,OFFSET strPromptMsg
    call WriteString
    call Crlf
    mov  messageLen,0

ReadMsgLoop:
    call ReadChar               ; AL = character, not echoed by ReadChar
    cmp  al,13
    je   ReadMsgDone
    cmp  al,10
    je   ReadMsgDone
    cmp  al,8
    je   ReadMsgBackspace
    cmp  al,9
    jne  ReadMsgCheckRange
    mov  al,' '                 ; store Tab as a space
ReadMsgCheckRange:
    cmp  al,32
    jb   ReadMsgLoop
    cmp  al,126
    ja   ReadMsgLoop
    cmp  messageLen,MAX_MESSAGE
    jae  ReadMsgLoop
    mov  esi,OFFSET messageBuffer
    add  esi,messageLen
    mov  [esi],al
    inc  messageLen
    call WriteChar              ; echo the accepted character
    jmp  ReadMsgLoop

ReadMsgBackspace:
    cmp  messageLen,0
    je   ReadMsgLoop
    dec  messageLen
    mov  al,8
    call WriteChar
    mov  al,' '
    call WriteChar
    mov  al,8
    call WriteChar
    jmp  ReadMsgLoop

ReadMsgDone:
    call Crlf
    cmp  messageLen,0
    jne  ReadMsgOk
    mov  edx,OFFSET errEmptyMessage
    call SetError
    ret
ReadMsgOk:
    mov  esi,OFFSET messageBuffer
    add  esi,messageLen
    mov  BYTE PTR [esi],0
    clc
    ret
ReadMessageCustom ENDP

; Hidden passphrase input: each accepted character is shown only as '*'.
ReadPassphraseHidden PROC USES eax edx esi
    mov  edx,OFFSET strPromptPass
    call WriteString
    mov  passLen,0

ReadPassLoop:
    call ReadChar
    cmp  al,13
    je   ReadPassDone
    cmp  al,10
    je   ReadPassDone
    cmp  al,8
    je   ReadPassBackspace
    cmp  al,32
    jb   ReadPassLoop
    cmp  al,126
    ja   ReadPassLoop
    cmp  passLen,MAX_PASSPHRASE
    jae  ReadPassLoop
    mov  esi,OFFSET passBuffer
    add  esi,passLen
    mov  [esi],al
    inc  passLen
    mov  al,'*'
    call WriteChar
    jmp  ReadPassLoop

ReadPassBackspace:
    cmp  passLen,0
    je   ReadPassLoop
    dec  passLen
    mov  al,8
    call WriteChar
    mov  al,' '
    call WriteChar
    mov  al,8
    call WriteChar
    jmp  ReadPassLoop

ReadPassDone:
    call Crlf
    cmp  passLen,0
    jne  ReadPassOk
    mov  edx,OFFSET errEmptyPass
    call SetError
    ret
ReadPassOk:
    mov  esi,OFFSET passBuffer
    add  esi,passLen
    mov  BYTE PTR [esi],0
    clc
    ret
ReadPassphraseHidden ENDP

; DJB2: hash = 5381; for each character hash = hash*33 + character.
; The typed passphrase is wiped immediately after hashing and is never
; written to the BMP or any other file.
HashPassphraseAndWipe PROC USES eax ecx edx esi edi
    mov  eax,5381
    mov  esi,OFFSET passBuffer
HashLoop:
    movzx edx,BYTE PTR [esi]
    cmp  edx,0
    je   HashDone
    imul eax,eax,33
    add  eax,edx
    inc  esi
    jmp  HashLoop
HashDone:
    mov  passHash,eax
    mov  edi,OFFSET passBuffer
    mov  ecx,MAX_PASSPHRASE + 1
    call ZeroBuffer
    mov  passLen,0
    ret
HashPassphraseAndWipe ENDP

; ============================================================================
; Packing, checksum, frame building and cipher
; ============================================================================
ComputeFrameLengths PROC USES eax ecx edx
    mov  eax,messageLen
    mov  ecx,7
    mul  ecx
    add  eax,7
    shr  eax,3                  ; CEIL(messageLen * 7 / 8)
    mov  packedLen,eax
    add  eax,FRAME_HEADER
    mov  frameLen,eax
    shl  eax,3
    mov  frameBits,eax
    ret
ComputeFrameLengths ENDP

PrintCapacityCheck PROC USES eax edx
    mov  edx,OFFSET strCapTitle
    call WriteString
    call Crlf
    mov  eax,messageLen
    mov  edx,OFFSET strCapMessage
    call PrintLabelDec
    mov  eax,packedLen
    mov  edx,OFFSET strCapPacked
    call PrintLabelDec
    mov  eax,frameLen
    mov  edx,OFFSET strCapNeeded
    call PrintLabelDec
    mov  eax,capacityBytes
    mov  edx,OFFSET strCapAvailable
    call PrintLabelDec
    mov  eax,frameBits
    mov  edx,OFFSET strCapBitsNeed
    call PrintLabelDec
    mov  eax,pixelBytes
    mov  edx,OFFSET strCapBitsAvail
    call PrintLabelDec
    call Crlf
    ret
PrintCapacityCheck ENDP

; Packs each ASCII character into seven bits, least-significant bit first.
; Example: eight characters use 56 bits = 7 bytes instead of 8 bytes.
PackMessage PROC USES eax ebx ecx edx esi edi
    mov  esi,OFFSET messageBuffer
    mov  edi,OFFSET packedBuffer
    xor  ebx,ebx                ; bit accumulator
    xor  ecx,ecx                ; valid bits currently in accumulator
    mov  edx,messageLen         ; characters remaining

PackLoop:
    cmp  edx,0
    je   PackFlush
    push edx
    movzx eax,BYTE PTR [esi]
    push ecx
    shl  eax,cl                 ; place this 7-bit character above old bits
    pop  ecx
    or   ebx,eax
    add  ecx,7

PackEmit:
    cmp  ecx,8
    jb   PackNextChar
    mov  [edi],bl               ; emit the lowest complete byte
    inc  edi
    shr  ebx,8
    sub  ecx,8
    jmp  PackEmit

PackNextChar:
    inc  esi
    pop  edx
    dec  edx
    jmp  PackLoop

PackFlush:
    cmp  ecx,0
    je   PackDone
    mov  [edi],bl               ; final partial byte, unused high bits are 0
PackDone:
    ret
PackMessage ENDP

; Reverses PackMessage. Returns CF = 1 if a recovered character is not
; printable ASCII, which is another wrong-passphrase/corruption check.
UnpackMessage PROC USES eax ebx ecx edx esi edi
    mov  esi,OFFSET packedBuffer
    mov  edi,OFFSET messageBuffer
    xor  ebx,ebx                ; bit accumulator
    xor  ecx,ecx                ; valid bits in accumulator
    xor  edx,edx                ; characters produced

UnpackLoop:
    cmp  edx,messageLen
    jae  UnpackDone
UnpackFill:
    cmp  ecx,7
    jae  UnpackExtract
    movzx eax,BYTE PTR [esi]
    push ecx
    shl  eax,cl
    pop  ecx
    or   ebx,eax
    inc  esi
    add  ecx,8
    jmp  UnpackFill

UnpackExtract:
    mov  eax,ebx
    and  eax,7Fh
    cmp  eax,32
    jb   UnpackBadText
    cmp  eax,126
    ja   UnpackBadText
    mov  [edi],al
    inc  edi
    shr  ebx,7
    sub  ecx,7
    inc  edx
    jmp  UnpackLoop

UnpackBadText:
    mov  edx,OFFSET errBadText
    call SetError
    ret
UnpackDone:
    mov  BYTE PTR [edi],0
    clc
    ret
UnpackMessage ENDP

; Receives ESI = data, ECX = count. Returns EAX = 16-bit checksum.
; Fletcher-style sums modulo 255 catch changed or wrongly decrypted bytes.
ChecksumData PROC USES ebx ecx edx esi
    xor  ebx,ebx                ; sum1
    xor  edx,edx                ; sum2
ChecksumLoop:
    cmp  ecx,0
    je   ChecksumDone
    movzx eax,BYTE PTR [esi]
    add  ebx,eax
    cmp  ebx,255
    jb   ChecksumSum1Ok
    sub  ebx,255
ChecksumSum1Ok:
    add  edx,ebx
    cmp  edx,255
    jb   ChecksumSum2Ok
    sub  edx,255
ChecksumSum2Ok:
    inc  esi
    dec  ecx
    jmp  ChecksumLoop
ChecksumDone:
    mov  eax,edx
    shl  eax,8
    or   eax,ebx
    ret
ChecksumData ENDP

BuildFrame PROC USES eax ecx esi edi
    mov  edi,OFFSET frameBuffer
    mov  BYTE PTR [edi],'G'
    mov  BYTE PTR [edi+1],'H'
    mov  BYTE PTR [edi+2],'P'
    mov  BYTE PTR [edi+3],'X'
    mov  eax,messageLen
    mov  WORD PTR [edi+4],ax
    mov  eax,frameChecksum
    mov  WORD PTR [edi+6],ax

    mov  esi,OFFSET packedBuffer
    add  edi,FRAME_HEADER
    mov  ecx,packedLen
    cld
    rep  movsb
    ret
BuildFrame ENDP

ResetCrypto PROC USES eax
    mov  eax,passHash
    xor  eax,9E3779B9h          ; separate cipher state from stride hash use
    cmp  eax,0
    jne  ResetCryptoOk
    mov  eax,0A5A5A5A5h
ResetCryptoOk:
    mov  encState,eax
    mov  encIndex,0
    ret
ResetCrypto ENDP

; Advances a 32-bit LCG and returns its top byte in AL.
; state = state * 1664525 + 1013904223 (all arithmetic modulo 2^32)
NextKeyByte PROC
    mov  eax,encState
    imul eax,eax,1664525
    add  eax,1013904223
    mov  encState,eax
    shr  eax,24
    ret
NextKeyByte ENDP

; Receives ESI = data, ECX = count.
; cipherByte = ROL(plainByte XOR keyByte, (index MOD 7) + 1)
EncryptBytes PROC USES eax ebx ecx edx esi edi
    mov  edi,ecx                ; bytes remaining
EncryptLoop:
    cmp  edi,0
    je   EncryptDone
    movzx ebx,BYTE PTR [esi]
    call NextKeyByte            ; AL = key byte
    xor  bl,al

    mov  eax,encIndex
    xor  edx,edx
    mov  ecx,7
    div  ecx                    ; EDX = index MOD 7
    lea  ecx,[edx+1]            ; rotate by 1..7, never by 0 or 8
    rol  bl,cl

    mov  [esi],bl
    inc  esi
    inc  encIndex
    dec  edi
    jmp  EncryptLoop
EncryptDone:
    ret
EncryptBytes ENDP

; Exact inverse of EncryptBytes. The key stream and index continue across
; calls, which lets extraction decrypt the 8-byte header first and then
; continue with the payload without restarting the cipher.
DecryptBytes PROC USES eax ebx ecx edx esi edi
    mov  edi,ecx
DecryptLoop:
    cmp  edi,0
    je   DecryptDone
    movzx ebx,BYTE PTR [esi]

    mov  eax,encIndex
    xor  edx,edx
    mov  ecx,7
    div  ecx
    lea  ecx,[edx+1]
    ror  bl,cl                  ; undo ROL first

    call NextKeyByte
    xor  bl,al                  ; then undo XOR

    mov  [esi],bl
    inc  esi
    inc  encIndex
    dec  edi
    jmp  DecryptLoop
DecryptDone:
    ret
DecryptBytes ENDP

; Receives EAX and EBX. Returns EAX = greatest common divisor.
GreatestCommonDivisor PROC USES ebx edx
GcdLoop:
    cmp  ebx,0
    je   GcdDone
    xor  edx,edx
    div  ebx                    ; EDX = remainder
    mov  eax,ebx
    mov  ebx,edx
    jmp  GcdLoop
GcdDone:
    ret
GreatestCommonDivisor ENDP

; Derives start and stride from the passphrase hash.
; GCD(stride, pixelBytes) = 1 is the no-repeat guarantee.
DeriveStrideAndStart PROC USES eax ebx ecx edx
    cmp  pixelBytes,1
    ja   DeriveSizeOk
    mov  edx,OFFSET errStride
    call SetError
    ret
DeriveSizeOk:
    mov  eax,passHash
    xor  edx,edx
    div  pixelBytes
    mov  startPos,edx

    mov  eax,passHash
    shr  eax,16
    mov  ecx,pixelBytes
    dec  ecx
    xor  edx,edx
    div  ecx
    inc  edx                    ; candidate in 1 .. pixelBytes-1
    mov  candidateStep,edx

DeriveCandidateLoop:
    mov  eax,candidateStep
    mov  ebx,pixelBytes
    call GreatestCommonDivisor
    cmp  eax,1
    je   DeriveFound
    inc  candidateStep
    mov  eax,candidateStep
    cmp  eax,pixelBytes
    jb   DeriveCandidateLoop
    mov  candidateStep,1        ; 1 is always coprime, so this terminates
    jmp  DeriveCandidateLoop

DeriveFound:
    mov  eax,candidateStep
    mov  strideStep,eax
    mov  eax,startPos
    mov  currentPos,eax
    clc
    ret
DeriveStrideAndStart ENDP

AdvancePosition PROC USES eax
    mov  eax,currentPos
    add  eax,strideStep
    cmp  eax,pixelBytes
    jb   AdvanceDone
    sub  eax,pixelBytes         ; pos+stride < 2*pixelBytes, one subtract is enough
AdvanceDone:
    mov  currentPos,eax
    ret
AdvancePosition ENDP

; ============================================================================
; LSB embedding and extraction
; ============================================================================
; Embeds the encrypted frameBuffer, least-significant bit of each frame byte
; first. The dashboard must already be drawn; this procedure updates the
; progress bar and hex monitor live.
EmbedFrameBits PROC USES eax ebx ecx edx esi edi
    call ResetSnapshot
    mov  snapAvailable,1
    mov  progressPercent,0
    mov  eax,frameBits
    mov  progressTotalBits,eax
    mov  totalTouchedBits,0
    mov  bitLoopIndex,0
    call DrawProgressBar

EmbedBitLoop:
    mov  eax,bitLoopIndex
    cmp  eax,frameBits
    jae  EmbedBitsDone

    ; Select one frame bit: byte = index / 8, bit = index MOD 8.
    mov  eax,bitLoopIndex
    shr  eax,3
    mov  esi,OFFSET frameBuffer
    add  esi,eax
    movzx ebx,BYTE PTR [esi]
    mov  ecx,bitLoopIndex
    and  ecx,7
    shr  ebx,cl
    and  ebx,1                  ; EBX = hidden bit

    ; Target pixel byte = imageBuffer + pixelOffset + currentPos.
    mov  esi,OFFSET imageBuffer
    add  esi,pixelOffset
    add  esi,currentPos
    movzx eax,BYTE PTR [esi]
    mov  hexBefore,eax
    mov  edx,eax
    and  edx,0FEh               ; clear only bit 0
    or   edx,ebx                ; insert the hidden bit
    mov  [esi],dl
    mov  hexAfter,edx
    mov  hexBit,ebx
    mov  eax,currentPos
    mov  hexPosition,eax
    mov  eax,bitLoopIndex
    inc  eax
    mov  hexIndex,eax
    mov  eax,frameBits
    mov  hexTotal,eax

    ; Save the first 32 target bytes for DumpMem comparison.
    cmp  totalTouchedBits,SNAPSHOT_COUNT
    jae  EmbedSnapshotDone
    mov  edi,OFFSET beforeSnap
    add  edi,totalTouchedBits
    mov  eax,hexBefore
    mov  [edi],al
    mov  edi,OFFSET afterSnap
    add  edi,totalTouchedBits
    mov  eax,hexAfter
    mov  [edi],al
    mov  edi,OFFSET hiddenSnap
    add  edi,totalTouchedBits
    mov  eax,hexBit
    mov  [edi],al
EmbedSnapshotDone:

    call AdvancePosition
    inc  bitLoopIndex
    inc  totalTouchedBits

    ; Update the dashboard every 128 bits and at completion.
    mov  eax,totalTouchedBits
    mov  ecx,100
    mul  ecx
    xor  edx,edx
    div  progressTotalBits
    mov  progressPercent,eax
    mov  eax,totalTouchedBits
    and  eax,127
    cmp  eax,0
    je   EmbedUpdateDashboard
    mov  eax,totalTouchedBits
    cmp  eax,frameBits
    jne  EmbedBitLoop
EmbedUpdateDashboard:
    call DrawProgressBar
    call UpdateHexMonitor
    jmp  EmbedBitLoop

EmbedBitsDone:
    mov  progressPercent,100
    call DrawProgressBar
    call UpdateHexMonitor
    ret
EmbedFrameBits ENDP

; Extracts extractCount bytes into frameBuffer + extractOffset.
; currentPos, totalTouchedBits and the snapshot continue across calls, so
; the header can be read first and the payload second without restarting.
ExtractBits PROC USES eax ebx ecx edx esi edi
    mov  eax,extractCount
    shl  eax,3
    mov  bitLoopTotal,eax
    mov  bitLoopIndex,0

ExtractBitLoop:
    mov  eax,bitLoopIndex
    cmp  eax,bitLoopTotal
    jae  ExtractBitsDone

    ; Destination frame byte. Clear it when its first bit is processed.
    mov  eax,bitLoopIndex
    shr  eax,3
    mov  edi,OFFSET frameBuffer
    add  edi,extractOffset
    add  edi,eax
    mov  eax,bitLoopIndex
    and  eax,7
    cmp  eax,0
    jne  ExtractDestinationReady
    mov  BYTE PTR [edi],0
ExtractDestinationReady:

    ; Read bit 0 of the target pixel byte without modifying the image.
    mov  esi,OFFSET imageBuffer
    add  esi,pixelOffset
    add  esi,currentPos
    movzx eax,BYTE PTR [esi]
    mov  hexBefore,eax
    mov  hexAfter,eax
    mov  ebx,eax
    and  ebx,1
    mov  hexBit,ebx
    mov  eax,currentPos
    mov  hexPosition,eax
    mov  eax,totalTouchedBits
    inc  eax
    mov  hexIndex,eax
    mov  eax,progressTotalBits
    mov  hexTotal,eax

    cmp  ebx,0
    je   ExtractBitStored
    mov  ecx,bitLoopIndex
    and  ecx,7
    mov  edx,1
    shl  edx,cl
    or   BYTE PTR [edi],dl
ExtractBitStored:

    cmp  totalTouchedBits,SNAPSHOT_COUNT
    jae  ExtractSnapshotDone
    push edi
    mov  edi,OFFSET beforeSnap
    add  edi,totalTouchedBits
    mov  eax,hexBefore
    mov  [edi],al
    mov  edi,OFFSET afterSnap
    add  edi,totalTouchedBits
    mov  eax,hexAfter
    mov  [edi],al
    mov  edi,OFFSET hiddenSnap
    add  edi,totalTouchedBits
    mov  eax,hexBit
    mov  [edi],al
    pop  edi
ExtractSnapshotDone:

    call AdvancePosition
    inc  bitLoopIndex
    inc  totalTouchedBits

    cmp  progressTotalBits,0
    je   ExtractBitLoop
    mov  eax,totalTouchedBits
    mov  ecx,100
    mul  ecx
    xor  edx,edx
    div  progressTotalBits
    cmp  eax,100
    jbe  ExtractProgressOk
    mov  eax,100
ExtractProgressOk:
    mov  progressPercent,eax
    mov  eax,totalTouchedBits
    and  eax,127
    cmp  eax,0
    je   ExtractUpdateDashboard
    mov  eax,bitLoopIndex
    cmp  eax,bitLoopTotal
    jne  ExtractBitLoop
ExtractUpdateDashboard:
    call DrawProgressBar
    call UpdateHexMonitor
    jmp  ExtractBitLoop

ExtractBitsDone:
    ret
ExtractBits ENDP

; ============================================================================
; Menu operations
; ============================================================================
EmbedOperation PROC USES eax ebx ecx edx esi edi
    mov  edx,OFFSET strEmbedTitle
    call FormHeader
    call PromptFilename
    jc   EmbedFail
    call CheckOutputName
    jc   EmbedFail
    call LoadBMPFile
    jc   EmbedFail
    call DisplayBMPHeader

    call ReadMessageCustom
    jc   EmbedFail
    call ComputeFrameLengths
    call PrintCapacityCheck

    ; Reject before passphrase entry, packing, embedding or writing.
    mov  eax,frameLen
    cmp  eax,capacityBytes
    jbe  EmbedCapacityOk
    mov  edx,OFFSET errCapacity
    mov  logPtr1,edx
    mov  logPtr2,OFFSET strEmpty
    mov  logPtr3,OFFSET strEmpty
    call WriteString
    call Crlf
    call PauseScreen
    ret
EmbedCapacityOk:

    call ReadPassphraseHidden
    jc   EmbedFail
    call HashPassphraseAndWipe
    call PackMessage

    mov  esi,OFFSET packedBuffer
    mov  ecx,packedLen
    call ChecksumData
    mov  frameChecksum,eax
    call BuildFrame
    call ResetCrypto
    mov  esi,OFFSET frameBuffer
    mov  ecx,frameLen
    call EncryptBytes
    call DeriveStrideAndStart
    jc   EmbedFail

    mov  logPtr1,OFFSET strLogEmbedding
    mov  logPtr2,OFFSET strEmpty
    mov  logPtr3,OFFSET strEmpty
    call DrawDashboard
    call EmbedFrameBits
    call SaveOutputFile
    jc   EmbedFail

    call WipeSecrets
    mov  logPtr1,OFFSET strLogEmbedded
    mov  logPtr2,OFFSET strLogOutput
    mov  logPtr3,OFFSET strEmpty
    mov  progressPercent,100

    mov  edx,OFFSET strSuccessTitle
    call FormHeader
    mov  edx,OFFSET strDoneEmbed1
    call WriteString
    call Crlf
    mov  edx,OFFSET strDoneEmbed2
    call WriteString
    call Crlf
    call Crlf

    mov  eax,messageLen
    mov  edx,OFFSET strDoneMsgLen
    call PrintLabelDec
    mov  eax,packedLen
    mov  edx,OFFSET strDonePacked
    call PrintLabelDec
    mov  eax,frameLen
    mov  edx,OFFSET strDoneFrame
    call PrintLabelDec
    mov  eax,frameBits
    mov  edx,OFFSET strDoneBits
    call PrintLabelDec

    mov  edx,OFFSET strDoneUsed
    call WriteString
    mov  eax,frameBits
    mov  ecx,100
    mul  ecx
    xor  edx,edx
    div  pixelBytes
    call WriteDec
    mov  edx,OFFSET strPercent
    call WriteString
    call Crlf
    call Crlf

    mov  edx,OFFSET strDoneMaxChange
    call WriteString
    call Crlf
    mov  edx,OFFSET strDoneDumpHint
    call WriteString
    call Crlf
    call PauseScreen
    ret

EmbedFail:
    call WipeSecrets
    call ShowOperationError
    ret
EmbedOperation ENDP

ExtractOperation PROC USES eax ebx ecx edx esi edi
    mov  edx,OFFSET strExtractTitle
    call FormHeader
    call PromptFilename
    jc   ExtractFail
    call LoadBMPFile
    jc   ExtractFail
    call DisplayBMPHeader
    call ReadPassphraseHidden
    jc   ExtractFail
    call HashPassphraseAndWipe
    call DeriveStrideAndStart
    jc   ExtractFail
    call ResetCrypto
    call ResetSnapshot
    mov  snapAvailable,1
    mov  progressPercent,0
    mov  progressTotalBits,64   ; first read only the encrypted 8-byte header
    mov  totalTouchedBits,0
    mov  logPtr1,OFFSET strLogExtract
    mov  logPtr2,OFFSET strEmpty
    mov  logPtr3,OFFSET strEmpty
    call DrawDashboard

    mov  extractOffset,0
    mov  extractCount,FRAME_HEADER
    call ExtractBits
    mov  esi,OFFSET frameBuffer
    mov  ecx,FRAME_HEADER
    call DecryptBytes

    cmp  BYTE PTR frameBuffer[0],'G'
    jne  ExtractNoMessage
    cmp  BYTE PTR frameBuffer[1],'H'
    jne  ExtractNoMessage
    cmp  BYTE PTR frameBuffer[2],'P'
    jne  ExtractNoMessage
    cmp  BYTE PTR frameBuffer[3],'X'
    jne  ExtractNoMessage

    movzx eax,WORD PTR frameBuffer[4]
    cmp  eax,1
    jb   ExtractBadLength
    cmp  eax,MAX_MESSAGE
    ja   ExtractBadLength
    mov  messageLen,eax
    movzx eax,WORD PTR frameBuffer[6]
    mov  frameChecksum,eax
    call ComputeFrameLengths

    mov  eax,frameLen
    cmp  eax,capacityBytes
    ja   ExtractBadLength

    ; Continue from the next stride position and the next cipher byte.
    mov  eax,frameBits
    mov  progressTotalBits,eax
    mov  extractOffset,FRAME_HEADER
    mov  eax,packedLen
    mov  extractCount,eax
    call ExtractBits
    mov  esi,OFFSET frameBuffer
    add  esi,FRAME_HEADER
    mov  ecx,packedLen
    call DecryptBytes

    mov  esi,OFFSET frameBuffer
    add  esi,FRAME_HEADER
    mov  ecx,packedLen
    call ChecksumData
    cmp  eax,frameChecksum
    jne  ExtractBadChecksum

    mov  esi,OFFSET frameBuffer
    add  esi,FRAME_HEADER
    mov  edi,OFFSET packedBuffer
    mov  ecx,packedLen
    cld
    rep  movsb
    call UnpackMessage
    jc   ExtractFail

    call WipeSecrets
    mov  logPtr1,OFFSET strLogExtracted
    mov  logPtr2,OFFSET strLogRecovered
    mov  logPtr3,OFFSET strEmpty
    mov  progressPercent,100

    mov  edx,OFFSET strSuccessTitle
    call FormHeader
    mov  edx,OFFSET strDoneExtract1
    call WriteString
    call Crlf
    call Crlf
    call SetBrightTheme
    mov  edx,OFFSET messageBuffer
    call WriteString
    call Crlf
    call SetGreenTheme
    call Crlf
    mov  eax,messageLen
    mov  edx,OFFSET strDoneMsgLen
    call PrintLabelDec
    mov  edx,OFFSET strDoneExtract2
    call WriteString
    call Crlf
    call PauseScreen
    ret

ExtractNoMessage:
    mov  edx,OFFSET errNoMessage
    call SetError
    jmp  ExtractFail
ExtractBadLength:
    mov  edx,OFFSET errBadLength
    call SetError
    jmp  ExtractFail
ExtractBadChecksum:
    mov  edx,OFFSET errBadChecksum
    call SetError
    jmp  ExtractFail
ExtractFail:
    call WipeSecrets
    call ShowOperationError
    ret
ExtractOperation ENDP

InspectOperation PROC USES edx
    mov  edx,OFFSET strInspectTitle
    call FormHeader
    call PromptFilename
    jc   InspectFail
    call LoadBMPFile
    jc   InspectFail
    call DisplayBMPHeader
    call PauseScreen
    ret
InspectFail:
    call ShowOperationError
    ret
InspectOperation ENDP

MemoryComparison PROC USES eax ebx ecx edx esi
    mov  edx,OFFSET strMemoryTitle
    call FormHeader
    cmp  snapAvailable,0
    jne  MemoryAvailable
    mov  edx,OFFSET strMemNone
    call WriteString
    call Crlf
    call PauseScreen
    ret

MemoryAvailable:
    mov  edx,OFFSET strMemBefore
    call WriteString
    call Crlf
    mov  esi,OFFSET beforeSnap
    mov  ecx,SNAPSHOT_COUNT
    mov  ebx,1
    call DumpMem
    call Crlf

    mov  edx,OFFSET strMemAfter
    call WriteString
    call Crlf
    mov  esi,OFFSET afterSnap
    mov  ecx,SNAPSHOT_COUNT
    mov  ebx,1
    call DumpMem
    call Crlf

    mov  edx,OFFSET strMemBits
    call WriteString
    call Crlf
    mov  esi,OFFSET hiddenSnap
    mov  ecx,SNAPSHOT_COUNT
    call WriteBitBytes
    call Crlf
    call Crlf

    mov  edx,OFFSET strMemExplain1
    call WriteString
    call Crlf
    mov  edx,OFFSET strMemExplain2
    call WriteString
    call Crlf
    call PauseScreen
    ret
MemoryComparison ENDP

HelpOperation PROC USES edx
    mov  edx,OFFSET strHelpTitle
    call FormHeader
    mov  edx,OFFSET strHelp1
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp2
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp3
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp4
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp5
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp6
    call WriteString
    call Crlf
    call Crlf
    mov  edx,OFFSET strHelp7
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp8
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp9
    call WriteString
    call Crlf
    call Crlf
    mov  edx,OFFSET strHelp10
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp11
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp12
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp13
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp14
    call WriteString
    call Crlf
    mov  edx,OFFSET strHelp15
    call WriteString
    call Crlf
    call PauseScreen
    ret
HelpOperation ENDP

END main
