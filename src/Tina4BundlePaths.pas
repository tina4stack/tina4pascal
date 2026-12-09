unit Tina4BundlePaths;

{ Where a desktop app's UI lives when it runs from a macOS .app bundle.

  `tina4pascal release macos` copies the page (app.html, src/templates/,
  assets/, fonts/) into <App>.app/Contents/Resources. A dev run finds those
  files relative to the working directory, but Finder starts an app with the
  working directory "/", and the scaffolded main.pas passes GetCurrentDir as
  the template dir. RunApp asks this unit, and when the app is in a bundle and
  the template is not where it was pointed, switches to Contents/Resources.
  No dependencies, so a headless test drives it with real folders. }

{$mode delphi}{$H+}

interface

{ True when ExePath is inside a .app bundle, the template is not found from
  TemplateDir (relative to Cwd), and Contents/Resources has it. Then
  TemplateDir is rewritten to point into Resources and ResourcesDir is the
  directory the app should change to (so relative asset and icon paths
  resolve). Inline markup (a Template containing '<') is never touched. }
function Tina4ResolveBundle(const ExePath, Cwd: string; var TemplateDir: string;
  const Template: string; out ResourcesDir: string): Boolean;

implementation

uses SysUtils;

function InDir(const Dir, Base: string): string;
begin
  // an absolute Dir stays as it is; a relative one hangs off Base
  if (Dir <> '') and (Dir[1] = PathDelim) then Result := Dir
  else Result := IncludeTrailingPathDelimiter(Base) + Dir;
end;

function Tina4ResolveBundle(const ExePath, Cwd: string; var TemplateDir: string;
  const Template: string; out ResourcesDir: string): Boolean;
const Marker = '.app/Contents/MacOS/';
var exeDir, res, cur, mapped: string;
begin
  Result := False;
  ResourcesDir := '';
  if (Template = '') or (Pos('<', Template) > 0) then Exit;      // inline markup
  exeDir := IncludeTrailingPathDelimiter(ExtractFilePath(ExpandFileName(ExePath)));
  if Copy(exeDir, Length(exeDir) - Length(Marker) + 1, Length(Marker)) <> Marker then Exit;
  res := IncludeTrailingPathDelimiter(ExpandFileName(exeDir + '../Resources'));
  if not DirectoryExists(res) then Exit;
  // found where the app pointed? then it is a dev run: leave it alone
  cur := IncludeTrailingPathDelimiter(ExpandFileName(InDir(TemplateDir, Cwd)));
  if FileExists(cur + Template) then Exit;
  // the scaffold passes GetCurrentDir (Finder makes that "/"), and '' means
  // "the working directory": both become Resources. A relative dir such as
  // src/templates maps under Resources, the way the bundle copies it.
  if (TemplateDir = '') or
     (IncludeTrailingPathDelimiter(ExpandFileName(TemplateDir)) =
      IncludeTrailingPathDelimiter(ExpandFileName(Cwd))) then mapped := res
  else if TemplateDir[1] <> PathDelim then mapped := res + TemplateDir
  else Exit;                         // another absolute folder: the app's own choice
  mapped := IncludeTrailingPathDelimiter(ExpandFileName(mapped));
  if not FileExists(mapped + Template) then Exit;
  TemplateDir := ExcludeTrailingPathDelimiter(mapped);
  ResourcesDir := res;
  Result := True;
end;

end.
