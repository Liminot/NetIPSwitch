#ifndef WiresharkInstaller
  #define WiresharkInstaller "Wireshark-4.6.10-x64.exe"
#endif

#define MyAppName      "倍福控制器连接工具"
#define MyAppVersion   "2.1.0"
#define MyAppPublisher "Internal Engineering Tool"

[Setup]
AppId={{450F1F7D-7186-4F59-85C8-72606F6AFC04}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\NetIPSwitch
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=dist
OutputBaseFilename=NetIPSwitch-Setup-{#MyAppVersion}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
SetupIconFile=assets\NetIPSwitch.ico
ShowLanguageDialog=no
UninstallDisplayIcon={app}\NetIPSwitch.exe
UninstallDisplayName={#MyAppName}
VersionInfoVersion={#MyAppVersion}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} Setup
VersionInfoProductName=NetIPSwitch
CloseApplications=no
RestartApplications=no

[Languages]
Name: "chinesesimplified"; MessagesFile: "vendor\ChineseSimplified.isl"

[Files]
Source: "build\NetIPSwitch.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "src\*"; DestDir: "{app}\src"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "assets\*"; DestDir: "{app}\assets"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "vendor\TcXaeMgmt\*"; DestDir: "{app}\modules\TcXaeMgmt"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "README.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "vendor\{#WiresharkInstaller}"; DestDir: "{tmp}"; Flags: dontcopy

[Dirs]
Name: "{commonappdata}\NetIPSwitch"; Flags: uninsneveruninstall

[InstallDelete]
Type: files; Name: "{autodesktop}\NetIPSwitch.lnk"

[Icons]
Name: "{autodesktop}\倍福控制器连接工具"; Filename: "{app}\NetIPSwitch.exe"; WorkingDir: "{app}"; IconFilename: "{app}\NetIPSwitch.exe"; IconIndex: 0; Comment: "发现并连接倍福控制器"

[Code]
const
  WiresharkInstallerFile = '{#WiresharkInstaller}';

function FindTsharkPath(): string;
var
  I: Integer;
  Drives: string;
  P: string;
begin
  Result := '';
  P := ExpandConstant('{pf}\Wireshark\tshark.exe');
  if FileExists(P) then begin Result := P; Exit; end;
  P := ExpandConstant('{pf32}\Wireshark\tshark.exe');
  if FileExists(P) then begin Result := P; Exit; end;
  P := ExpandConstant('{localappdata}\Programs\Wireshark\tshark.exe');
  if FileExists(P) then begin Result := P; Exit; end;
  Drives := 'CDEFGHIJKLMNOPQRSTUVWXYZ';
  for I := 1 to Length(Drives) do begin
    P := Drives[I] + ':\Program Files\Wireshark\tshark.exe';
    if FileExists(P) then begin Result := P; Exit; end;
    P := Drives[I] + ':\Program Files (x86)\Wireshark\tshark.exe';
    if FileExists(P) then begin Result := P; Exit; end;
  end;
end;

function NpcapInstalled(): Boolean;
begin
  Result :=
    RegKeyExists(HKLM, 'SYSTEM\CurrentControlSet\Services\npcap') or
    FileExists(ExpandConstant('{sys}\drivers\npcap.sys')) or
    FileExists(ExpandConstant('{sys}\Npcap\wpcap.dll'));
end;

function WiresharkReady(): Boolean;
begin
  Result := (FindTsharkPath() <> '') and NpcapInstalled();
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  InstallerPath: string;
  ResultCode: Integer;
begin
  NeedsRestart := False;
  Result := '';
  if WiresharkReady() then Exit;

  ExtractTemporaryFile(WiresharkInstallerFile);
  InstallerPath := ExpandConstant('{tmp}\' + WiresharkInstallerFile);
  if not FileExists(InstallerPath) then begin
    Result := '无法提取内嵌的 Wireshark 安装包，安装已中止。';
    Exit;
  end;

  if not Exec(InstallerPath, '', '', SW_SHOW, ewWaitUntilTerminated, ResultCode) then begin
    Result := '无法启动 Wireshark 安装向导，安装已中止。';
    Exit;
  end;

  if not WiresharkReady() then begin
    Result := '被动嗅探需要 tshark 和 Npcap。请重新运行本安装包，在 Wireshark 向导中完成安装并勾选 Install Npcap。';
    Exit;
  end;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = wpFinished then
    WizardForm.FinishedLabel.Caption :=
      '倍福控制器连接工具安装完成。' + #13#10#13#10 +
      'tshark 与 Npcap 已就绪，完整发现功能可用。' + #13#10 +
      '双击桌面快捷方式，选择连接控制器的网卡，然后点击“发现并连接”。';
end;
