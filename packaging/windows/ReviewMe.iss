; ReviewMe Windows 安装包（Inno Setup 6）。CI 里用：ISCC /DAppVersion=2.1.1 /DBuildNumber=12 ReviewMe.iss
#ifndef AppVersion
  #define AppVersion "2.1.1"
#endif
#ifndef BuildNumber
  #define BuildNumber "0"
#endif

[Setup]
AppId={{6A2D9F14-3B7E-4C58-9E12-8F4B0D7C3A95}
AppName=ReviewMe
AppVersion={#AppVersion}.{#BuildNumber}
AppVerName=ReviewMe {#AppVersion} (build {#BuildNumber})
AppPublisher=longjs404
DefaultDirName={localappdata}\Programs\ReviewMe
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
OutputDir=..\..\dist
OutputBaseFilename=ReviewMe-Setup-{#AppVersion}
SetupIconFile=..\..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\ReviewMe.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked
Name: "startup"; Description: "Start ReviewMe in the tray when Windows starts (for review reminders)"; Flags: unchecked

[Files]
Source: "..\..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\ReviewMe"; Filename: "{app}\ReviewMe.exe"; AppUserModelID: "Longjs.ReviewMe"
Name: "{autodesktop}\ReviewMe"; Filename: "{app}\ReviewMe.exe"; Tasks: desktopicon; AppUserModelID: "Longjs.ReviewMe"

[Registry]
; reviewme:// 链接（LitDesk、ResearchNote 等软件里点“在 ReviewMe 里打开”）
Root: HKCU; Subkey: "Software\Classes\reviewme"; ValueType: string; ValueName: ""; ValueData: "URL:ReviewMe Protocol"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\reviewme"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\reviewme\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: """{app}\ReviewMe.exe"",0"
Root: HKCU; Subkey: "Software\Classes\reviewme\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\ReviewMe.exe"" ""%1"""
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "ReviewMe"; ValueData: """{app}\ReviewMe.exe"" --minimized"; Tasks: startup; Flags: uninsdeletevalue

[Run]
Filename: "{app}\ReviewMe.exe"; Description: "Launch ReviewMe"; Flags: nowait postinstall skipifsilent
