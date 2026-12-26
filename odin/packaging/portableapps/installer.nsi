; The .paf.exe: installs or updates Audio Book Studio Portable. Our own script, for makensis on Linux.
; It follows what the PortableApps.com menu expects: /DESTINATION=X:\PortableApps\ and the values below.
;   makensis -DAPP=<folder> -DOUT=<file> -DVERSION=1.2.3.4 -DSHOWN=<version> -DFORMAT=3.7 installer.nsi
Unicode true
!define ID "AudioBookStudioPortable"
!define NAME "Audio Book Studio Portable"
Name "${NAME}"
OutFile "${OUT}"
InstallDir "\${ID}"                 ; "Browse" adds this name to the chosen folder
RequestExecutionLevel user
SetCompressor /SOLID lzma
SetCompressorDictSize 32
BrandingText "${NAME} ${SHOWN}"
VIProductVersion "${VERSION}"
VIFileVersion "${VERSION}"
VIAddVersionKey ProductName "${NAME}"
VIAddVersionKey FileDescription "${NAME}"
VIAddVersionKey FileVersion "${VERSION}"
VIAddVersionKey ProductVersion "${VERSION}"
VIAddVersionKey LegalCopyright "GNU General Public License, version 3 or later"
VIAddVersionKey PortableApps.comFormatVersion "${FORMAT}"
VIAddVersionKey PortableApps.comAppID "${ID}"

!include MUI2.nsh
!include FileFunc.nsh
!include LogicLib.nsh
!insertmacro GetDrives
Var Automatic
Var Found
Var Try

!define MUI_ICON "${APP}/App/AppInfo/appicon.ico"
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TEXT "This puts ${NAME} into a folder of your choice, for example on a USB stick.$\r$\n$\r$\nIt changes nothing else on this computer. To remove it, delete its folder.$\r$\n$\r$\nIf it is there already, it is updated and your settings are kept."
!define MUI_PAGE_CUSTOMFUNCTION_PRE unattended
!insertmacro MUI_PAGE_WELCOME
!define MUI_PAGE_CUSTOMFUNCTION_PRE unattended
!define MUI_PAGE_CUSTOMFUNCTION_LEAVE checkfolder
!insertmacro MUI_PAGE_DIRECTORY
!define MUI_PAGE_CUSTOMFUNCTION_SHOW hide
!insertmacro MUI_PAGE_INSTFILES
!define MUI_PAGE_CUSTOMFUNCTION_PRE unattended
!define MUI_FINISHPAGE_RUN "$INSTDIR\${ID}.exe"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_LANGUAGE "English"

Function unattended
  ${If} $Automatic == "true"
    Abort
  ${EndIf}
FunctionEnd

Function hide
  ${GetParameters} $R1
  ClearErrors
  ${GetOptions} $R1 "/HIDEINSTALLER=" $R0
  ${If} $Automatic == "true"
  ${AndIf} $R0 == "true"
    HideWindow
  ${EndIf}
FunctionEnd

Function drive
  ${If} $Found == ""
  ${AndIf} $9 != "A:\"
  ${AndIf} $9 != "B:\"
  ${AndIf} ${FileExists} "$9PortableApps\*.*"
    StrCpy $Found "$9PortableApps"
  ${EndIf}
  Push $0
FunctionEnd

Function .onInit
  ${GetParameters} $R1
  ClearErrors
  ${GetOptions} $R1 "/DESTINATION=" $R0
  ${IfNot} ${Errors}
  ${AndIf} $R0 != ""
    StrCpy $R2 $R0 1 -1
    ${If} $R2 != "\"
      StrCpy $R0 "$R0\"
    ${EndIf}
    StrCpy $INSTDIR "$R0${ID}"
    StrCpy $Automatic "true"
    SetAutoClose true
    ClearErrors
    ${GetOptions} $R1 "/SILENT=" $R0
    ${If} $R0 == "true"
      SetSilent silent
    ${EndIf}
    Return
  ${EndIf}
  ${GetDrives} "HDD+FDD" drive
  ${If} $Found == ""
    StrCpy $INSTDIR "$EXEDIR\${ID}"
  ${Else}
    StrCpy $INSTDIR "$Found\${ID}"
  ${EndIf}
FunctionEnd

; Another program's folder stays untouched.
Function checkfolder
  ${If} ${FileExists} "$INSTDIR\*.*"
  ${AndIfNot} ${FileExists} "$INSTDIR\${ID}.exe"
    ${DirState} "$INSTDIR" $R0
    ${If} $R0 == 1
      MessageBox MB_OK|MB_ICONEXCLAMATION "This folder holds other files. Please choose an empty one, or one with ${NAME}."
      Abort
    ${EndIf}
  ${EndIf}
FunctionEnd

Section
  ; an update replaces the program and leaves Data alone
  ${If} ${FileExists} "$INSTDIR\${ID}.exe"
    StrCpy $Try 0
    again:
    ClearErrors
    ${If} ${FileExists} "$INSTDIR\App\AudioBookStudio\AudioBookStudio.exe"
      Delete "$INSTDIR\App\AudioBookStudio\AudioBookStudio.exe"
    ${EndIf}
    ${If} ${Errors}
      MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "${NAME} is still open. Close it, then try again." /SD IDCANCEL IDRETRY again
      SetErrorLevel 2
      Quit
    ${EndIf}
    RMDir /r "$INSTDIR\App"
    RMDir /r "$INSTDIR\Other"
  ${EndIf}
  SetOutPath "$INSTDIR"
  ClearErrors
  File /r "${APP}/*"
  CreateDirectory "$INSTDIR\Data"
SectionEnd
