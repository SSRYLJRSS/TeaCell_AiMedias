; Flutter 版 NSIS 安装钩子：等价移植自 src-tauri/nsis/installer-hooks.nsh，
; 但不依赖 Tauri 的 utils.nsh/FileAssociation.nsh/Win\COM.nsh/Win\Propkey.nsh，
; 只用标准 NSIS + MUI2/LogicLib/FileFunc。安装范围与原 Tauri 1.0.2 一致：
; 当前用户、HKCU 卸载键 Software\Microsoft\Windows\CurrentVersion\Uninstall\TeaCell AI Media Manager。
; 数据目录 %APPDATA%\bagertea_ai_media_v2 从不读写/删除。

!macro TeaCellFlutterCheckAppRunning
  Push $0
  nsExec::ExecToStack 'cmd /C tasklist /FI "IMAGENAME eq ${MAINBINARYNAME}" /NH | find /I "${MAINBINARYNAME}" >NUL'
  Pop $0
  StrCmp $0 "0" app_running 0
  Goto app_not_running
app_running:
  MessageBox MB_OK|MB_ICONSTOP "茶馆正在运行。请先退出茶馆，再重新运行安装程序。$\r$\nTeaCell AI Media Manager is running. Close it and run the installer again." /SD IDOK
  Abort
app_not_running:
  Pop $0
!macroend

; 旧中文名「茶馆」安装替换：非静默时征得确认后静默卸载旧版；静默安装 fail-closed。
!macro TeaCellFlutterPreInstall
  Push $R0
  Push $R1
  Push $R2
  ; per-machine 旧「茶馆」安装需要管理员卸载，当前 per-user 安装器无法安全替换：直接拒绝。
  ReadRegStr $R2 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\茶馆" "UninstallString"
  StrCmp $R2 "" legacy_machine_done
  MessageBox MB_OK|MB_ICONSTOP "检测到为所有用户安装的旧版茶馆。请先以管理员身份正常卸载旧版，再运行本安装程序；不要删除素材库或软件数据。$\r$\nA per-machine 茶馆 installation was found. Uninstall it first, then run this installer again. Do not delete your library or application data." /SD IDOK
  Abort
legacy_machine_done:
  ReadRegStr $R2 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\茶馆" "UninstallString"
  StrCmp $R2 "" legacy_done
  ReadRegStr $R0 HKCU "Software\TeaCell\茶馆" ""
  StrCmp $R0 "" legacy_refuse
  ReadRegStr $R1 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\茶馆" "Publisher"
  StrCmp $R1 "TeaCell" 0 legacy_refuse
  IfFileExists "$R0\uninstall.exe" 0 legacy_refuse
  ; A rename migration requires user confirmation; silent installs fail closed.
  IfSilent legacy_refuse
  MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "Replace the existing 茶馆 installation with TeaCell AI Media Manager? Your library and application data will be kept.$\r$\n是否替换已有茶馆安装？素材库和软件数据将保留。" IDYES legacy_replace
  Abort
legacy_replace:
  ClearErrors
  ExecWait '"$R0\uninstall.exe" /S _?=$R0' $R2
  IfErrors legacy_refuse
  StrCmp $R2 0 0 legacy_refuse
  ; Do not proceed if the old uninstaller left its registration behind.
  ReadRegStr $R1 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\茶馆" "UninstallString"
  StrCmp $R1 "" legacy_done
legacy_refuse:
  MessageBox MB_OK|MB_ICONSTOP "The previous 茶馆 installation could not be safely replaced. Uninstall it normally, then run this installer again. Do not delete your library or application data.$\r$\n无法安全替换旧安装。请先正常卸载旧版后重试，不要删除素材库或软件数据。" /SD IDOK
  Abort
legacy_done:
  Pop $R2
  Pop $R1
  Pop $R0
!macroend

; 每次安装/重装写入新的 GUID 安装标识（独立于被保留的用户数据），
; 供 Rust `services::installation` 检测重装后重新邀请新手教程。
!macro TeaCellFlutterPostInstall
  Push $0
  Push $1
  Push $2
  FileOpen $2 "$INSTDIR\installation-id.txt" w
  IfErrors postinstall_id_failed
  System::Call 'ole32::CoCreateGuid(g .r0) i.r1'
  IfErrors postinstall_id_failed
  StrCmp $1 0 0 postinstall_id_failed
  FileWrite $2 "$0$\r$\n"
  IfErrors postinstall_id_write_failed
  FileClose $2
  Goto postinstall_id_done
postinstall_id_write_failed:
  FileClose $2
postinstall_id_failed:
  MessageBox MB_OK|MB_ICONSTOP "无法写入安装标识，请检查安装目录权限后重试。$\r$\nCould not write the installation identifier. Check permissions for the install directory and try again." /SD IDOK
  Abort
postinstall_id_done:
  Pop $2
  Pop $1
  Pop $0
!macroend

!macro TeaCellFlutterPreUninstall
  Delete "$INSTDIR\installation-id.txt"
!macroend
