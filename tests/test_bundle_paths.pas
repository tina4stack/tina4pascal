program test_bundle_paths;
{ Tina4BundlePaths.Tina4ResolveBundle against REAL folders: a temp project and
  a temp "<Name>.app" laid out the way `tina4pascal release macos` builds it.

  What it proves:
    - Finder launch (cwd "/", scaffold passes GetCurrentDir): the template is
      found in Contents/Resources, and that is the directory to change to
    - a relative template dir (src/templates) maps into Resources too
    - a dev run (template next to cwd) is left alone, even inside a bundle
    - a binary outside any .app is left alone
    - inline markup is never treated as a file
    - a bundle without the template in Resources is left alone

  Build + run from the repo root:
    fpc -Mdelphi -Fusrc -FEbuild/unit -FUbuild/unit tests/test_bundle_paths.pas && build/unit/test_bundle_paths }
{$mode delphi}{$H+}

uses SysUtils, Tina4BundlePaths;

var
  Fails: Integer = 0; Total: Integer = 0;

procedure Check(Cond: Boolean; const Msg: string);
begin
  Inc(Total);
  if Cond then WriteLn('  ok   ', Msg)
  else begin WriteLn('  FAIL ', Msg); Inc(Fails); end;
end;

procedure Touch(const Path: string);
var F: TextFile;
begin
  ForceDirectories(ExtractFileDir(Path));
  AssignFile(F, Path); Rewrite(F); WriteLn(F, '<p>ok</p>'); CloseFile(F);
end;

function Slash(const S: string): string;
begin
  Result := IncludeTrailingPathDelimiter(S);
end;

var
  Root, App, Exe, Res, Dev, Dir, Out: string;
  R: Boolean;
begin
  WriteLn('=== bundle paths (real temp folders) ===');
  Root := Slash(GetTempDir(False)) + 'tina4_bundle_' + IntToStr(GetProcessID) + PathDelim;
  App := Root + 'Demo.app' + PathDelim;
  Exe := App + 'Contents/MacOS/demo';
  Res := App + 'Contents/Resources' + PathDelim;
  Dev := Root + 'project' + PathDelim;
  Touch(Exe);
  Touch(Res + 'app.html');
  Touch(Res + 'src/templates/index.twig');
  Touch(Dev + 'app.html');

  // Finder: cwd "/", the scaffold's GetCurrentDir is "/" too
  Dir := '/';
  R := Tina4ResolveBundle(Exe, '/', Dir, 'app.html', Out);
  Check(R, 'Finder launch with the page only in Resources is resolved');
  Check(FileExists(Slash(Dir) + 'app.html') and (Pos('Contents/Resources', Dir) > 0),
        'template dir points into Contents/Resources (got "' + Dir + '")');
  Check(Slash(Out) = Slash(ExpandFileName(Res)),
        'the app changes to Contents/Resources (got "' + Out + '")');

  // empty template dir means "relative to cwd"
  Dir := '';
  R := Tina4ResolveBundle(Exe, '/', Dir, 'app.html', Out);
  Check(R and FileExists(Slash(Dir) + 'app.html'), 'an empty template dir resolves into Resources');

  // a relative template dir maps under Resources
  Dir := 'src/templates';
  R := Tina4ResolveBundle(Exe, '/', Dir, 'index.twig', Out);
  Check(R and FileExists(Slash(Dir) + 'index.twig'),
        'src/templates maps to Resources/src/templates (got "' + Dir + '")');

  // dev run: the page is next to cwd, so nothing changes, even from a bundle
  Dir := Dev;
  R := Tina4ResolveBundle(Exe, Dev, Dir, 'app.html', Out);
  Check((not R) and (Dir = Dev) and (Out = ''), 'a dev run that finds its page is left alone');

  // not in a bundle at all
  Dir := '/';
  R := Tina4ResolveBundle(Root + 'build/macos/demo', '/', Dir, 'app.html', Out);
  Check((not R) and (Dir = '/'), 'a plain binary (no .app) is left alone');

  // inline markup is the UI itself, never a file
  Dir := '/';
  R := Tina4ResolveBundle(Exe, '/', Dir, '<h1>inline</h1>', Out);
  Check((not R) and (Dir = '/'), 'inline markup is not resolved as a file');

  // the bundle does not carry the template
  Dir := '/';
  R := Tina4ResolveBundle(Exe, '/', Dir, 'missing.html', Out);
  Check((not R) and (Dir = '/'), 'a template missing from Resources is left alone');

  WriteLn(Total - Fails, '/', Total, ' assertions passed.');
  if Fails = 0 then WriteLn('ALL TESTS PASS')
  else begin WriteLn('FAILURES: ', Fails); Halt(1); end;
end.
