; 茶馆 AI 素材管理（Flutter 主线）Windows 安装器模板。
; 仅 NSIS 单个 .exe（不生成 MSI）；由 scripts/desktop.mjs --frontend flutter 调用
; makensis 独立编译，不依赖 Tauri 的附加 include/插件，也不依赖 Tauri CLI。
;
; 覆盖升级语义（与旧 Tauri 1.0.2 一致）：
;   - 安装范围：当前用户（RequestExecutionLevel user），默认 $LOCALAPPDATA\TeaCell AI Media Manager；
;   - 卸载键：HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\TeaCell AI Media Manager；
;   - 安装记录：HKCU\Software\TeaCell\TeaCell AI Media Manager 默认值 = $INSTDIR；
;   - 快捷方式名：「茶馆」（桌面 + 开始菜单 Programs\茶馆.lnk）；
;   - 主程序名：teacell_ai_media_manager.exe；
;   - 用户数据目录 %APPDATA%\bagertea_ai_media_v2 从不触碰、卸载不删除。
; 支持 /S 静默安装与卸载、/D=安装目录、/NS 不创建快捷方式。

Unicode true
ManifestDPIAware true
RequestExecutionLevel user

!include "MUI2.nsh"
!include "FileFunc.nsh"
!include "LogicLib.nsh"

!ifndef PRODUCTNAME
  !define PRODUCTNAME "TeaCell AI Media Manager"
!endif
!ifndef SHORTCUTNAME
  !define SHORTCUTNAME "茶馆"
!endif
!ifndef MAINBINARYNAME
  !define MAINBINARYNAME "teacell_ai_media_manager.exe"
!endif
!ifndef VERSION
  !define VERSION "1.0.2"
!endif
!ifndef BUNDLEID
  !define BUNDLEID "com.bagertea.aimdeias"
!endif
!ifndef STAGE_DIR
  !error "STAGE_DIR 未定义：请通过 /DSTAGE_DIR=<staging目录> 传给 makensis"
!endif
!ifndef OUTFILE
  !error "OUTFILE 未定义：请通过 /DOUTFILE=<输出exe> 传给 makensis"
!endif

!define MANUFACTURER "TeaCell"
!define HOMEPAGE "https://github.com/SSRYLJRSS/TeaCell_AiMedias"
!define UNINSTKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCTNAME}"
!define MANUKEY "Software\${MANUFACTURER}"
!define MANUPRODUCTKEY "${MANUKEY}\${PRODUCTNAME}"

!include "teacell-flutter-hooks.nsh"

Name "${PRODUCTNAME}"
OutFile "${OUTFILE}"
InstallDir "$LOCALAPPDATA\${PRODUCTNAME}"
InstallDirRegKey HKCU "${MANUPRODUCTKEY}" ""
BrandingText "${PRODUCTNAME}"
ShowInstDetails show
ShowUnInstDetails show

SetCompressor /SOLID lzma
SetCompressorDictSize 32

VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "${PRODUCTNAME}"
VIAddVersionKey "FileDescription" "${PRODUCTNAME} Setup"
VIAddVersionKey "CompanyName" "${MANUFACTURER}"
VIAddVersionKey "LegalCopyright" "Copyright (c) 2026 TeaCell contributors"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "ProductVersion" "${VERSION}"

!ifdef INSTALLERICON
  !define MUI_ICON "${INSTALLERICON}"
  !define MUI_UNICON "${INSTALLERICON}"
!endif

!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\${MAINBINARYNAME}"
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_RESERVEFILE_LANGDLL

Var NoShortcutMode

Function .onInit
  ; 静默安装 /S 由 NSIS 原生处理；/NS 跳过快捷方式。
  ${GetOptions} $CMDLINE "/NS" $NoShortcutMode
  ${IfNot} ${Errors}
    StrCpy $NoShortcutMode "1"
  ${EndIf}
  SetShellVarContext current
FunctionEnd

Function un.onInit
  SetShellVarContext current
FunctionEnd

Section "Install"
  SetShellVarContext current
  SetOutPath "$INSTDIR"

  !insertmacro TeaCellFlutterCheckAppRunning
  !insertmacro TeaCellFlutterPreInstall

  ; 只清理安装目录内由本应用拥有的旧目录（不触碰 %APPDATA%\bagertea_ai_media_v2 用户数据）。
  ; 旧 Tauri 1.0.2 布局含 binaries/、native/、LICENSES/；Flutter 布局含 data/、agent-host/、licenses/。
  RMDir /r "$INSTDIR\agent-host"
  RMDir /r "$INSTDIR\data"
  RMDir /r "$INSTDIR\licenses"
  RMDir /r "$INSTDIR\LICENSES"
  RMDir /r "$INSTDIR\binaries"
  RMDir /r "$INSTDIR\native"

  ; 释放 staging 目录中的全部运行时资源：主程序、Flutter 运行库、teacell_bridge.dll、
  ; libmpv-2.dll、ffmpeg/ffprobe、VC runtime、agent-host、licenses、LICENSE/NOTICE。
  File /r "${STAGE_DIR}\*.*"

  WriteUninstaller "$INSTDIR\uninstall.exe"

  ; 保存安装目录（与原 Tauri 1.0.2 相同的 HKCU 键）。
  WriteRegStr HKCU "${MANUPRODUCTKEY}" "" "$INSTDIR"

  ; 添加/删除程序登记（键名与旧 Tauri 1.0.2 完全一致，覆盖而非并列）。
  WriteRegStr HKCU "${UNINSTKEY}" "DisplayName" "${PRODUCTNAME}"
  WriteRegStr HKCU "${UNINSTKEY}" "DisplayIcon" "$INSTDIR\${MAINBINARYNAME}"
  WriteRegStr HKCU "${UNINSTKEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINSTKEY}" "Publisher" "${MANUFACTURER}"
  WriteRegStr HKCU "${UNINSTKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTKEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKCU "${UNINSTKEY}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  WriteRegStr HKCU "${UNINSTKEY}" "MainBinaryName" "${MAINBINARYNAME}"
  WriteRegDWORD HKCU "${UNINSTKEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTKEY}" "NoRepair" 1
  WriteRegStr HKCU "${UNINSTKEY}" "URLInfoAbout" "${HOMEPAGE}"
  WriteRegStr HKCU "${UNINSTKEY}" "URLUpdateInfo" "${HOMEPAGE}"
  WriteRegStr HKCU "${UNINSTKEY}" "HelpLink" "${HOMEPAGE}"
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0
  WriteRegDWORD HKCU "${UNINSTKEY}" "EstimatedSize" "$0"

  ; 快捷方式名保持「茶馆」；删除旧版可能留下的英文产品名快捷方式（仅本应用目录内的链接名）。
  Delete "$DESKTOP\${PRODUCTNAME}.lnk"
  Delete "$SMPROGRAMS\${PRODUCTNAME}.lnk"
  ${If} $NoShortcutMode != "1"
    Delete "$DESKTOP\${SHORTCUTNAME}.lnk"
    CreateShortcut "$DESKTOP\${SHORTCUTNAME}.lnk" "$INSTDIR\${MAINBINARYNAME}" "" "$INSTDIR\${MAINBINARYNAME}" 0
    Delete "$SMPROGRAMS\${SHORTCUTNAME}.lnk"
    CreateShortcut "$SMPROGRAMS\${SHORTCUTNAME}.lnk" "$INSTDIR\${MAINBINARYNAME}" "" "$INSTDIR\${MAINBINARYNAME}" 0
  ${EndIf}

  !insertmacro TeaCellFlutterPostInstall
SectionEnd

Section "Uninstall"
  SetShellVarContext current

  !insertmacro TeaCellFlutterCheckAppRunningForUninstall
  !insertmacro TeaCellFlutterPreUninstall

  ; 只删除本应用文件/目录；绝不触碰 %APPDATA%\bagertea_ai_media_v2 素材库与数据。
  RMDir /r "$INSTDIR\agent-host"
  RMDir /r "$INSTDIR\data"
  RMDir /r "$INSTDIR\licenses"
  RMDir /r "$INSTDIR\LICENSES"
  RMDir /r "$INSTDIR\binaries"
  RMDir /r "$INSTDIR\native"
  Delete "$INSTDIR\*.dll"
  Delete "$INSTDIR\${MAINBINARYNAME}"
  Delete "$INSTDIR\ffmpeg.exe"
  Delete "$INSTDIR\ffprobe.exe"
  Delete "$INSTDIR\LICENSE"
  Delete "$INSTDIR\NOTICE"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"

  ; 文件仍被占用/未删净时不得继续删快捷方式与注册键，保留卸载项供用户关闭占用后重试。
  IfFileExists "$INSTDIR\${MAINBINARYNAME}" uninstall_incomplete 0
  IfFileExists "$INSTDIR\teacell_bridge.dll" uninstall_incomplete 0
  IfFileExists "$INSTDIR\*.exe" uninstall_incomplete 0
  IfFileExists "$INSTDIR\*.dll" uninstall_incomplete 0
  Goto uninstall_files_removed
uninstall_incomplete:
  MessageBox MB_OK|MB_ICONSTOP "部分程序文件未能删除（可能仍在运行或被占用），卸载已中止。请手动退出茶馆后重试；素材库和软件数据不会被删除。$\r$\nSome application files could not be removed (still running or locked). Uninstall stopped; quit the application and try again. Your library and application data will not be deleted." /SD IDOK
  Abort
uninstall_files_removed:

  Delete "$DESKTOP\${SHORTCUTNAME}.lnk"
  Delete "$SMPROGRAMS\${SHORTCUTNAME}.lnk"
  Delete "$DESKTOP\${PRODUCTNAME}.lnk"
  Delete "$SMPROGRAMS\${PRODUCTNAME}.lnk"

  DeleteRegKey HKCU "${UNINSTKEY}"
  DeleteRegKey HKCU "${MANUPRODUCTKEY}"
  DeleteRegKey /ifempty HKCU "${MANUKEY}"
SectionEnd
