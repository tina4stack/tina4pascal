unit Tina4LocationIOS;

{$mode delphi}{$H+}

interface

procedure InstallIOSLocation;

implementation

uses Tina4Location, Tina4Capabilities;

procedure tina4_ios_location_start; cdecl; external name 'tina4_ios_location_start';
procedure tina4_ios_location_stop; cdecl; external name 'tina4_ios_location_stop';
procedure tina4_ios_location_request; cdecl; external name 'tina4_ios_location_request';
procedure tina4_ios_location_start_background; cdecl; external name 'tina4_ios_location_start_background';
function tina4_ios_location_background_allowed: LongInt; cdecl; external name 'tina4_ios_location_background_allowed';

function IOSStart: TTina4CapabilityStatus;
begin tina4_ios_location_start; Result := tcsStarted; end;

function IOSStop: TTina4CapabilityStatus;
begin tina4_ios_location_stop; Result := tcsSuccess; end;

function IOSRequest: TTina4CapabilityStatus;
begin tina4_ios_location_request; Result := tcsStarted; end;

function IOSStartBackground: TTina4CapabilityStatus;
begin
  // no "location" background mode declared (tina4.json ios.backgroundModes):
  // unavailable, never the exception iOS raises (ADR-0021)
  if tina4_ios_location_background_allowed = 0 then
  begin
    tina4_ios_location_start_background;   // reports the reason to the page
    Exit(tcsUnavailable);
  end;
  tina4_ios_location_start_background;
  Result := tcsStarted;
end;

procedure InstallIOSLocation;
begin
  Tina4SetLocationStart(@IOSStart);
  Tina4SetLocationStop(@IOSStop);
  Tina4SetLocationRequest(@IOSRequest);
  Tina4SetLocationBackgroundStart(@IOSStartBackground);
end;

initialization
  InstallIOSLocation;

end.
