; Установщик КБЖУfidle для Windows (Inno Setup 6). Ставится без прав администратора.
#ifndef AppVer
  #define AppVer "1.0.0"
#endif

[Setup]
AppId=KBZHUfidle
AppName=КБЖУfidle
AppVersion={#AppVer}
AppVerName=КБЖУfidle {#AppVer}
AppPublisher=КБЖУfidle
DefaultDirName={localappdata}\Programs\KBZHUfidle
DefaultGroupName=КБЖУfidle
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\out
OutputBaseFilename=KBZHUfidle-Setup
SetupIconFile=..\assets\tray.ico
UninstallDisplayIcon={app}\KBZHU.exe
UninstallDisplayName=КБЖУfidle
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "Ярлык на рабочем столе"; GroupDescription: "Дополнительно:"
Name: "autostart"; Description: "Запускать вместе с Windows"; GroupDescription: "Дополнительно:"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\КБЖУfidle"; Filename: "{app}\KBZHU.exe"
Name: "{autodesktop}\КБЖУfidle"; Filename: "{app}\KBZHU.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "KBZHU"; ValueData: """{app}\KBZHU.exe"""; Tasks: autostart; Flags: uninsdeletevalue

[Run]
Filename: "{app}\KBZHU.exe"; Description: "Запустить КБЖУfidle"; Flags: nowait postinstall skipifsilent
