#ifndef WiresharkInstaller
  #define WiresharkInstaller "Wireshark-4.6.10-x64.exe"
#endif

#define MyAppName      "倍福控制器连接工具"
#define MyAppVersion   "2.2.0"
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
  WiresharkUninstallKey = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Wireshark';

function FindTsharkPath(): string;
var
  I: Integer;
  Drives: string;
  P: string;
  InstallLocation: string;
begin
  Result := '';
  if RegQueryStringValue(HKLM32, WiresharkUninstallKey, 'InstallLocation', InstallLocation) then
  begin
    P := AddBackslash(InstallLocation) + 'tshark.exe';
    if FileExists(P) then begin Result := P; Exit; end;
  end;
  if RegQueryStringValue(HKLM64, WiresharkUninstallKey, 'InstallLocation', InstallLocation) then
  begin
    P := AddBackslash(InstallLocation) + 'tshark.exe';
    if FileExists(P) then begin Result := P; Exit; end;
  end;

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

function WiresharkRegistered(): Boolean;
begin
  Result :=
    RegKeyExists(HKLM32, WiresharkUninstallKey) or
    RegKeyExists(HKLM64, WiresharkUninstallKey);
end;

function MissingDependencyMessage(ResultCode: Integer): String;
var
  HasTshark: Boolean;
  HasNpcap: Boolean;
  Detail: string;
begin
  HasTshark := FindTsharkPath() <> '';
  HasNpcap := NpcapInstalled();
  Detail := '';
  if ResultCode <> 0 then
    Detail := #13#10 + 'Wireshark 安装向导退出码：' + IntToStr(ResultCode);
  if (not HasTshark) and (not HasNpcap) then
    Result := '被动嗅探需要 tshark 和 Npcap，当前两者均未就绪。请重新运行本安装包，在 Wireshark 向导中完成 tshark 安装并勾选 Install Npcap。' + Detail
  else if not HasTshark then
    Result := '被动嗅探需要 tshark，但未检测到 tshark。请完整安装 Wireshark 或修复现有 Wireshark 的 tshark 组件后，重新运行本安装包。' + Detail
  else
    Result := '被动嗅探需要 Npcap，但未检测到 Npcap 驱动。请重新运行本安装包，在 Wireshark 向导中勾选 Install Npcap；若已有可用 Npcap，该复选框可能不可选。' + Detail;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  InstallerPath: string;
  ResultCode: Integer;
begin
  NeedsRestart := False;
  Result := '';
  if WiresharkReady() then Exit;

  if WiresharkRegistered() then
  begin
    if MsgBox(
         '检测到电脑已安装 Wireshark，但 tshark 或 Npcap 尚未就绪。' + #13#10 +
         '继续可能打开与现有版本不同的内嵌 Wireshark 安装向导，并可能触发版本替换。' + #13#10 +
         '建议先修复现有 Wireshark 的 tshark 组件或安装 Npcap。' + #13#10 + #13#10 +
         '是否仍要继续运行内嵌 Wireshark 安装向导？',
         mbConfirmation, MB_YESNO) <> IDYES then
    begin
      Result := '已取消内嵌 Wireshark 向导。请先修复现有 Wireshark 的 tshark 组件或安装 Npcap，然后重新运行本安装程序。';
      Exit;
    end;
  end;

  ExtractTemporaryFile(WiresharkInstallerFile);
  InstallerPath := ExpandConstant('{tmp}\' + WiresharkInstallerFile);
  if not FileExists(InstallerPath) then begin
    Result := '无法提取内嵌的 Wireshark 安装包，安装已中止。';
    Exit;
  end;

  if not Exec(InstallerPath, '', '', SW_SHOW, ewWaitUntilTerminated, ResultCode) then begin
    Result := '无法启动 Wireshark 安装向导（退出码：' + IntToStr(ResultCode) + '），安装已中止。';
    Exit;
  end;

  if not WiresharkReady() then begin
    Result := MissingDependencyMessage(ResultCode);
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
