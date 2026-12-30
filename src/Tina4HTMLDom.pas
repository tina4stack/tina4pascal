unit Tina4HTMLDom;

{
  Free Pascal port of the framework-agnostic DOM / CSS core of
  Tina4Delphi's Tina4HTMLRender.pas (THTMLTag, THTMLParser, TCSSRule,
  TCSSStyleSheet, TEdgeValues, TBoxShadow, TComputedStyle).

  Ported classes keep the Delphi method names, signatures and behaviour.
  Intentionally NOT ported (renderer / FMX / network side): TFileCache,
  TImageCache, TLayoutBox, TLayoutEngine, TTina4HTMLRender, and
  TCSSStyleSheet.LoadFromURL (System.Net dependency).

  Type substitutions for FPC 3.2.2:
    - TAlphaColor = Cardinal ($AARRGGBB layout preserved)
    - TTextAlign declared locally with FMX ordinal order (Center, Leading, Trailing)
    - String is AnsiString (UTF-8 in practice); entity decoding emits UTF-8
      byte sequences instead of UTF-16 code units.
}

{$mode delphi}{$H+}

interface

uses
  SysUtils, Classes, Math, Generics.Collections, Generics.Defaults;

type
  /// ARGB colour, $AARRGGBB — substitution for System.UITypes.TAlphaColor.
  TAlphaColor = Cardinal;

  /// Named colour constants (subset used by the DOM/CSS core), matching
  /// System.UITypes.TAlphaColors values exactly.
  TAlphaColors = record
  const
    Null      = TAlphaColor($00000000);
    Black     = TAlphaColor($FF000000);
    White     = TAlphaColor($FFFFFFFF);
    Red       = TAlphaColor($FFFF0000);
    Blue      = TAlphaColor($FF0000FF);
    Green     = TAlphaColor($FF008000);
    Gray      = TAlphaColor($FF808080);
    Silver    = TAlphaColor($FFC0C0C0);
    Fuchsia   = TAlphaColor($FFFF00FF);
    Aqua      = TAlphaColor($FF00FFFF);
    Lime      = TAlphaColor($FF00FF00);
    Orange    = TAlphaColor($FFFFA500);
    Yellow    = TAlphaColor($FFFFFF00);
    Cyan      = TAlphaColor($FF00FFFF);
    Magenta   = TAlphaColor($FFFF00FF);
    Lightgray = TAlphaColor($FFD3D3D3);
    Darkgray  = TAlphaColor($FFA9A9A9);
  end;

const
  claNull  = TAlphaColors.Null;
  claBlack = TAlphaColors.Black;
  claWhite = TAlphaColors.White;

type
  {$SCOPEDENUMS ON}
  /// Substitution for FMX.Types.TTextAlign — same member order.
  TTextAlign = (Center, Leading, Trailing);
  {$SCOPEDENUMS OFF}

  // ─────────────────────────────────────────────────────────────────────────
  // DOM Node
  // ─────────────────────────────────────────────────────────────────────────

  /// <summary>
  /// Represents a single node in the parsed HTML DOM tree. Stores the tag name,
  /// text content, inline styles, HTML attributes, and child nodes.
  /// </summary>
  THTMLTag = class
  public
    /// <summary>The HTML tag name (e.g. 'div', 'p', 'a'). '#text' for text nodes.</summary>
    TagName: string;
    /// <summary>The text content of this node (for text nodes).</summary>
    Text: string;
    /// <summary>Inline CSS styles parsed from the style attribute.</summary>
    Style: TDictionary<string, string>;
    /// <summary>HTML attributes dictionary (e.g. 'id', 'class', 'href', 'onclick').</summary>
    Attributes: TDictionary<string, string>;
    /// <summary>Ordered list of child nodes.</summary>
    Children: TList<THTMLTag>;
    /// <summary>Reference to the parent node. Nil for the root.</summary>
    Parent: THTMLTag;
    /// <summary>Pseudo-class runtime state. The renderer maintains these
    /// flags as the user mouses around / clicks; CSS selectors with
    /// `:hover`, `:active`, or `:focus` consult them at match time.</summary>
    IsHovered: Boolean;
    IsActive: Boolean;
    IsFocused: Boolean;
    /// <summary>::first-letter bookkeeping: on a `tina4::first-letter` synth node
    /// this points at the #text node its letter was sliced from, so InjectPseudo
    /// can prepend the letter back and stay idempotent across rebuilds.</summary>
    FLetterSrc: THTMLTag;
    /// <summary>The style last worked out for this tag, and the pass of StyleMemoBegin
    /// it belongs to. Owned; only TComputedStyle.ForTag uses it.</summary>
    FMemo: TObject;
    FMemoPass: Int64;
    /// <summary>Creates an empty tag with initialised dictionaries and child list.</summary>
    constructor Create;
    /// <summary>Frees all children recursively and the internal dictionaries.</summary>
    destructor Destroy; override;
    /// <summary>Returns an attribute value by name, or Default if not found.</summary>
    function GetAttribute(const Name: string; const Default: string = ''): string;
    /// <summary>Returns True if the attribute exists on this element.</summary>
    function HasAttribute(const Name: string): Boolean;
  end;

  // ─────────────────────────────────────────────────────────────────────────
  // HTML Parser
  // ─────────────────────────────────────────────────────────────────────────

  THTMLParser = class
  private
    FRoot: THTMLTag;
    FHTML: string;
    FPos: Integer;
    FLen: Integer;
    FInPre: Boolean;
    FStyleBlocks: TStringList;
    FLinkHrefs: TStringList;
    function Peek: Char;
    function PeekAt(Offset: Integer): Char;
    procedure Advance(Count: Integer = 1);
    function AtEnd: Boolean;
    procedure SkipWhitespace;
    procedure SkipComment;
    procedure SkipDoctype;
    procedure SkipRawContent(const TagName: string);
    function ReadRawContent(const TagName: string): string;
    function ReadTagName: string;
    function ReadAttributeValue: string;
    procedure ParseAttributes(Tag: THTMLTag);
    procedure ParseStyleAttribute(const StyleStr: string; Dict: TDictionary<string, string>);
    procedure ParseChildren(Parent: THTMLTag; const StopTag: string = '');
    class function IsVoidTag(const Name: string): Boolean; static;
    class function IsIgnoredTag(const Name: string): Boolean; static;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Parse(const HTML: string);
    property Root: THTMLTag read FRoot;
    property StyleBlocks: TStringList read FStyleBlocks;
    property LinkHrefs: TStringList read FLinkHrefs;
    class function DecodeEntities(const S: string): string; static;
    class function IsBlockTag(const Name: string): Boolean; static;
  end;

  // ─────────────────────────────────────────────────────────────────────────
  // CSS Stylesheet
  // ─────────────────────────────────────────────────────────────────────────

  TCSSDeclarations = TDictionary<string, string>;

  TCSSRule = class
  public
    Selector: string;
    Declarations: TCSSDeclarations;
    SourceOrder: Integer;  // Order in which rule appeared in CSS (for stable sorting)
    MediaCond: string;     // '' = always; else an @media condition to satisfy
    // Pre-classified routing key set at parse time so the cascade can
    // lookup-instead-of-scan. Determined from the rule's last selector
    // part (the one that targets the tag itself):
    //   '#X'  -> indexed by tag id 'X'
    //   '.X'  -> indexed by tag class 'X' (first class wins for multi-class)
    //   'tag' -> indexed by tag name
    //   ''    -> universal bucket (matched against every tag)
    RoutingKey: string;
    // Selector pre-tokenized at parse time:
    //   SelectorLower    — Selector.Trim.ToLower (cached)
    //   SelectorParts    — the simple selectors left-to-right (subject last)
    //   SelectorCombs    — combinator joining part[k] to part[k+1]:
    //                      'desc' | 'child' | 'adj' | 'sib' (len = parts-1)
    SelectorLower: string;
    SelectorParts: TStringArray;
    SelectorCombs: TStringArray;
    constructor Create;
    destructor Destroy; override;
  end;

  TCSSStyleSheetParseError = procedure(Sender: TObject;
    const Selector, Reason: string) of object;

  TCSSStyleSheet = class
  private
    FRules: TObjectList<TCSSRule>;
    FCustomProps: TDictionary<string, string>;
    FImportHrefs: TStringList;   // @import URLs discovered during parse (host fetches)
    FOnParseError: TCSSStyleSheetParseError;
    FHasInteractiveSelectors: Boolean;  // any rule uses :hover/:active/:focus?
    FHasPseudo: Boolean;                // any rule targets ::before / ::after
    FHasFirstLetter: Boolean;           // any rule targets ::first-letter
    FHasFirstLine: Boolean;             // any rule targets ::first-line
    FHasValueSelectors: Boolean;        // any rule asks for a field's value ([value=...])
    FHasCounters: Boolean;              // any rule sets counter-reset/counter-increment
    // Indexed cascade — rules grouped by their routing key so a tag
    // with class "btn" only checks rules that could plausibly match it.
    // (FPC note: declared as TObjectDictionary because FPC's rtl-generics
    // TObjectDictionary is not assignment-compatible with TDictionary;
    // behaviour — owned value lists — is identical to the Delphi original.)
    FRulesByKey: TObjectDictionary<string, TList<TCSSRule>>;
    FUniversalRules: TList<TCSSRule>;  // rules with empty RoutingKey
    // @media-conditional :root custom props: (condition, name, value)
    FMediaCustom: array of record Cond, Name, Val: string; end;
    // @font-face declarations: (css family name, src url) for the engine to fetch
    FFontFaces: array of record Family, Url: string; end;
    // @keyframes: name → stops (offset 0..1 + raw declaration block per stop)
    FKeyframes: array of record
      Name: string;
      Offsets: array of Single;
      Blocks: array of string;
    end;
    FHasMediaRules: Boolean;
    FMediaW: Single;                   // current viewport width for @media eval
    FMediaH: Single;                   // viewport height (0 = unknown → height/orientation permissive)
    FMediaDark: Boolean;               // prefers-color-scheme: dark active?
    procedure ParseFontFace(const DeclBlock: string);
    procedure ParseKeyframes(const Name, Inner: string);
    procedure ParseCSS(const CSSText: string); overload;
    procedure ParseBlock(const CSSText, MediaCond: string);
    function SelectorMatches(Rule: TCSSRule; Tag: THTMLTag): Boolean;
    function SelectorSpecificity(const Selector: string): Integer;
    procedure ClassifyRule(Rule: TCSSRule);
    procedure ClearRuleIndex;
  public
    constructor Create;
    destructor Destroy; override;
    procedure AddCSS(const CSSText: string);
    procedure Clear;
    procedure ApplyTo(Tag: THTMLTag; Declarations: TCSSDeclarations);
    { Merge the declarations of every `base::Which` (or `:Which`) rule that matches
      Tag into Decls (source order). Which is 'before' or 'after'. Returns True if
      any matched. Used to synthesise ::before/::after generated-content boxes. }
    function CollectPseudoStyle(Tag: THTMLTag; const Which: string; Decls: TCSSDeclarations): Boolean;
    { Set the live @media evaluation context (viewport width + dark scheme).
      Call before a cascade pass; rules/vars behind @media react to it. }
    procedure SetMediaContext(ViewportW: Single; Dark: Boolean); overload;
    procedure SetMediaContext(ViewportW, ViewportH: Single; Dark: Boolean); overload;
    { Does an @media condition currently hold? min-width/max-width +
      prefers-color-scheme: dark/light. Unknown features are permissive. }
    function MatchesMedia(const Cond: string): Boolean;
    { True if any @media rule was seen — lets the shell skip re-layout on a
      scheme/size change when nothing depends on it. }
    property HasMediaRules: Boolean read FHasMediaRules;
    { Downloadable-font declarations gathered from @font-face rules. The engine
      iterates these after parse, fetches each Url (async, disk-cached like an
      <img>), and calls Canvas.RegisterFont(Family, localPath) so the family
      name resolves to the fetched face. }
    function FontFaceCount: Integer;
    procedure GetFontFace(Index: Integer; out Family, Url: string);
    { @keyframes stops for an animation-name: the sorted offsets (0..1) and the
      raw declaration block at each. False if the name is unknown. }
    function KeyframeStops(const Name: string; out Offsets: TArray<Single>;
      out Blocks: TArray<string>): Boolean;
    function ResolveVar(const Value: string): string;
    function ResolveVarWith(const Value: string; Props: TDictionary<string, string>): string;
    property Rules: TObjectList<TCSSRule> read FRules;
    property OnParseError: TCSSStyleSheetParseError read FOnParseError write FOnParseError;
    /// <summary>
    /// True when any rule's selector contains `:hover`, `:active`, or
    /// `:focus`. Lets the renderer short-circuit mouse-tracking when no
    /// stylesheet rule cares about interactive state.
    /// </summary>
    property HasInteractiveSelectors: Boolean read FHasInteractiveSelectors;
    property HasPseudo: Boolean read FHasPseudo;
    property HasFirstLetter: Boolean read FHasFirstLetter;
    property HasFirstLine: Boolean read FHasFirstLine;
    property HasValueSelectors: Boolean read FHasValueSelectors;
    property HasCounters: Boolean read FHasCounters;
    property CustomProps: TDictionary<string, string> read FCustomProps;
    { @import URLs found while parsing (in encounter order). The host fetches
      each like a <link rel=stylesheet> and AddCSS's it (drain until empty for
      nested imports). }
    property ImportHrefs: TStringList read FImportHrefs;
  end;

  // ─────────────────────────────────────────────────────────────────────────
  // Computed Style
  // ─────────────────────────────────────────────────────────────────────────

  TEdgeValues = record
    Top, Right, Bottom, Left: Single;
    procedure Clear;
    procedure SetAll(V: Single);
    function Horz: Single;   // Left + Right
    function Vert: Single;   // Top + Bottom
    function Any: Boolean;   // True if any side > 0
  end;

  TBoxShadow = record
    OffsetX: Single;
    OffsetY: Single;
    BlurRadius: Single;
    SpreadRadius: Single;
    Color: TAlphaColor;
    Inset: Boolean;
    Active: Boolean;  // True when a box-shadow has been set
  end;

  TComputedStyle = record
    FontFamily: string;
    FontSize: Single;
    Bold: Boolean;
    FontWeight: Integer;   // 100..900 numeric weight (400 normal, 700 bold)
    Italic: Boolean;
    Color: TAlphaColor;
    BackgroundColor: TAlphaColor;
    TextDecoration: string;
    TextDecorationStyle: string;      // 'solid'|'double'|'dotted'|'dashed'|'wavy'
    TextDecorationColor: TAlphaColor;  // 0 => use text color
    UnderThickness: Single;   // text-decoration-thickness in px, 0 = auto
    UnderOffset: Single;      // text-underline-offset in px (0 = auto)
    TextEmphasisStyle: string;  // '' = none; e.g. 'filled dot', 'open circle', 'sesame' (inherited)
    TextEmphasisColor: TAlphaColor;  // 0 => use text color
    TextEmphasisOver: Boolean;  // True = mark over the text (default), False = under (inherited)
    TextAlign: TTextAlign;
    TextAlignSet: Boolean;     // text-align was explicitly set (vs inherited/initial 'start')
    TextJustify: Boolean;      // text-align: justify (spread slack across gaps)
    TextAlignLast: string;     // '' = auto | left/right/center/start/end/justify
    TabSize: Integer;          // tab width in space-widths (default 8)
    Direction: string;         // 'ltr' (default) | 'rtl' — inherited
    BidiForce: string;         // '' | 'rtl' | 'ltr' — forced by <bdo>/<bdi>, inherited to content
    BidiOverride: Boolean;     // True = <bdo> (override: reverse chars); False = <bdi> (isolate)
    LineHeight: Single;
    VerticalAlign: string;
    CaptionSide: string;        // '' | 'top' | 'bottom' (table <caption> placement)
    TableLayout: string;        // '' | 'auto' | 'fixed' (not inherited)
    EmptyCells: string;         // 'show' | 'hide' (inherited)
    Margin: TEdgeValues;
    Padding: TEdgeValues;
    BorderColors: array[0..3] of TAlphaColor;  // Top, Right, Bottom, Left
    BorderWidths: TEdgeValues;
    BorderStyle: string;   // solid (default) / dashed / dotted / double
    BorderRadius: Single;
    BorderRadii: array[0..3] of Single;  // TL, TR, BR, BL — -1 means inherit from BorderRadius
    BorderRadiiPct: array[0..3] of Boolean;  // that corner's radius is a % (resolve vs box at paint)
    ExplicitWidth: Single;
    ExplicitHeight: Single;
    AspectRatio: Single;   // width/height ratio (0 = none/auto)
    Display: string;
    WhiteSpace: string;
    TextWrap: string;   // '' | 'nowrap' | 'balance' | 'pretty' | 'stable' (inherited)
    BoxSizing: string;
    AppearanceNone: Boolean;    // appearance:none — strip native control chrome
    AccentColor: TAlphaColor;   // accent-color for checkboxes/radios/range (0=auto)
    CaretColor: TAlphaColor;    // caret-color for the text caret (0=auto)
    BackgroundExplicit: Boolean;// author declared a background (even 'transparent') —
                                // controls then keep it instead of the UA surface fill
    PointerEventsNone: Boolean; // pointer-events:none — transparent to hit-testing
    BorderCollapse: Boolean;    // border-collapse:collapse (default separate)
    BorderSpacing: Single;      // border-spacing (separate model), px
    CSSCursor: string;
    TextTransform: string;
    SmallCaps: Boolean;         // font-variant: small-caps
    FontStretch: Single;        // 1.0 = normal; <1 condensed, >1 expanded (synthetic)
    Opacity: Single;
    MinWidth: Single;
    MaxWidth: Single;
    MinHeight: Single;
    MaxHeight: Single;
    LetterSpacing: Single;
    WordSpacing: Single;        // extra px added to each inter-word space
    ListStyleInside: Boolean;   // list-style-position: inside
    TextIndent: Single;
    Quotes: string;             // CSS `quotes` (inherited): space-separated pairs for <q>
    Visibility: string;
    ListStyleType: string;
    ListStyleImage: string;     // list-style-image url (raw), '' = none
    Overflow: string;
    // overflow-x / overflow-y: per-axis scroll control.
    OverflowX: string;
    OverflowY: string;
    Resize: string;      // '' / 'none' (default) | 'both' | 'horizontal' | 'vertical'
    UserSelect: string;  // '' / 'auto' (default) | 'none' | 'text' | 'all' | 'contain' (inherited)
    WordBreak: string;
    OverflowWrap: string;
    Hyphens: string;   // 'manual' (default) | 'none' | 'auto' — inherited
    TextOverflow: string;
    LineClamp: Integer;   // -webkit-line-clamp: max lines before clipping (0 = none)
    BoxShadow: TBoxShadow;                 // first shadow (compat); full list below
    BoxShadows: array[0..7] of TBoxShadow; // all comma-separated shadows, [0] = on top
    BoxShadowCount: Integer;               // number of shadows in BoxShadows
    ObjectFit: string;     // 'fill' (default), 'cover', 'contain', 'none', 'scale-down'
    ObjectPosition: string; // '' (=center) or 'x y' keywords/percent for the fitted image
    BackgroundImage: string; // URL from background-image: url(...)
    BackgroundSize: string;  // 'auto', 'cover', 'contain', or explicit size
    CSSPosition: string;   // 'static', 'relative', 'absolute', 'fixed', 'sticky'
    CSSTop: Single;        // top offset for sticky/absolute positioning
    CSSLeft: Single;
    CSSRight: Single;
    CSSBottom: Single;
    ZIndex: Integer;       // paint order among siblings (0 = auto/default)
    OutlineWidth: Single;
    OutlineColor: TAlphaColor;
    OutlineStyle: string;       // 'solid' | 'dashed' | 'dotted' | 'none'
    OutlineOffset: Single;
    CSSFloat: string;      // 'none' (default) | 'left' | 'right'
    // CSS Flexbox (subset)
    FlexDirection: string;
    FlexWrap: string;
    JustifyContent: string;
    AlignItems: string;
    AlignContent: string;         // cross-axis distribution of wrapped lines
    FlexGrow: Single;
    FlexShrink: Single;
    FlexBasis: Single;
    FlexGap: Single;
    AlignSelf: string;            // per-item cross alignment ('' = inherit align-items)
    JustifyItems: string;         // grid inline-axis item alignment ('' = stretch)
    JustifySelf: string;          // per-item grid inline alignment ('' = inherit justify-items)
    CSSOrder: Integer;            // flex/grid `order`
    // CSS Grid (subset)
    GridTemplateColumns: string;  // track list: px / % / fr / repeat(n, size) / auto
    GridTemplateRows: string;
    GridAutoRows: string;    // implicit-row track size (grid-auto-rows)
    GridColumn: string;           // item placement: 'span N' (start/end lines TBD)
    GridRow: string;
    GridTemplateAreas: string;    // raw "…" "…" rows on the container
    GridArea: string;             // item's named area (or line shorthand)
    RowGap: Single;               // grid row / column gaps (independent)
    ColGap: Single;
    ColumnCount: Integer;         // CSS multicol: 0 = auto/none, else N columns
    ColumnWidth: Single;          // multicol ideal column width, -1 = auto
    ColumnRuleWidth: Single;      // rule between columns: 0 = none
    ColumnRuleColor: TAlphaColor;
    ColumnRuleStyle: string;      // 'none' (default) / solid / dashed / dotted / double
    ColumnSpan: string;           // '' | 'all' — element spans every multicol column
    // text-shadow: offsetX offsetY [blur] color
    TextShadowOffsetX: Single;
    TextShadowOffsetY: Single;
    TextShadowBlur: Single;
    TextShadowColor: TAlphaColor;
    TextShadowActive: Boolean;
    // background-position: percentage (negative sentinel) or pixel offset
    BgPosX: Single;
    BgPosY: Single;
    BgRepeat: string;
    // Linear gradient
    BgGradientStart: TAlphaColor;
    BgGradientEnd: TAlphaColor;
    BgGradientAngle: Single;     // degrees clockwise from `to top`
    BgGradientActive: Boolean;
    BgGradientRadial: Boolean;   // radial-gradient() vs linear-gradient()
    BgGradientConic: Boolean;    // conic-gradient() — angular sweep
    BgGradientRepeating: Boolean;// repeating-*-gradient() — tile the stop pattern
    BgGradientPeriodPx: Single;  // repeating: the stop-pattern length in px (0 = none)
    GradStopColors: array[0..7] of TAlphaColor;  // up to 8 colour stops
    GradStopPos: array[0..7] of Single;          // stop position 0..1, -1 = auto
    GradStopPosPx: array[0..7] of Single;        // stop position in px (-1 = none), for repeating
    GradStopCount: Integer;
    BackgroundClipText: Boolean;  // background-clip:text — paint the bg into the glyphs
    WritingMode: string;          // 'horizontal-tb' (default) | 'vertical-rl' | 'vertical-lr'
    TextOrientation: string;      // '' / 'mixed' (default) | 'upright' | 'sideways' (inherited; vertical modes)
    // CSS transforms (subset)
    TransformActive: Boolean;
    TransformTranslateX: Single;   // px part of the translate (calc markers resolved at paint)
    TransformTranslateY: Single;
    TransformTranslateXPct: Single; // % part, resolved against the box's OWN width at paint
    TransformTranslateYPct: Single; // % part, resolved against the box's OWN height at paint
    TransformRotate: Single;       // degrees clockwise
    TransformScaleX: Single;
    TransformScaleY: Single;
    TransformSkewX: Single;        // deg
    TransformSkewY: Single;        // deg
    TransformMatrixSet: Boolean;   // CSS matrix(a,b,c,d,e,f) present
    TransformMat: array[0..5] of Single; // a,b,c,d,e,f
    Transform3DSet: Boolean;       // chain contains a 3D function (rotateX/Y, translateZ, perspective(), …)
    TransformM3D: array[0..15] of Single; // row-major 4x4, point as column vector p' = M·p
    Perspective: Single;           // `perspective` property (viewing distance px), 0 = none
    PerspectiveOriginX: Single;    // px or %-marker (<-1.5 = %); default -50 = 50%
    PerspectiveOriginY: Single;
    Preserve3D: Boolean;           // transform-style: preserve-3d — children share the 3D space
    BackfaceHidden: Boolean;       // backface-visibility: hidden — cull faces pointing away
    ClipPath: string;              // CSS clip-path (inset/circle/ellipse/polygon), '' = none
    Filter: string;                // CSS filter chain (blur/grayscale/…), '' = none
    BackdropFilter: string;        // CSS backdrop-filter chain, '' = none
    MaskImage: string;             // CSS mask-image (gradient/url), '' = none
    MixBlendMode: string;          // CSS mix-blend-mode, '' = normal
    BackgroundBlendMode: string;   // CSS background-blend-mode ('' = normal): blend the bg image/gradient with the bg-color
    TransformOriginX: Single;      // px, or a %-marker (<-1.5); default -50 = 50%
    TransformOriginY: Single;
    // CSS animation (@keyframes-driven). Resolved per frame at paint time.
    AnimName: string;
    AnimDuration: Single;          // seconds (0 = no animation)
    AnimDelay: Single;
    AnimIterCount: Single;         // -1 = infinite
    AnimTiming: string;            // linear/ease/ease-in/ease-out/ease-in-out
    AnimDirection: string;         // normal/reverse/alternate/alternate-reverse
    // CSS transition — animate a property when it changes (hover/focus/DOM).
    TransitionDuration: Single;    // seconds (0 = none)
    TransitionDelay: Single;
    TransitionTiming: string;
    TransitionProp: string;        // 'all' or a specific property name
    CSSClear: string;   // 'none' (default) | 'left' | 'right' | 'both'
    procedure SetBorderWidth(W: Single);
    procedure SetBorderColor(C: TAlphaColor);
    function BorderColor: TAlphaColor;  // returns Top color (legacy compat)
    function CornerRadius(Index: Integer): Single;  // 0=TL, 1=TR, 2=BR, 3=BL
    function HasUniformRadius: Boolean;
    function MaxCornerRadius: Single;
    class function Default: TComputedStyle; static;
    class function WorkOut(Tag: THTMLTag; const ParentStyle: TComputedStyle; StyleSheet: TCSSStyleSheet): TComputedStyle; static;
    class function ForTag(Tag: THTMLTag; const ParentStyle: TComputedStyle; StyleSheet: TCSSStyleSheet = nil): TComputedStyle; static;
    class procedure ApplyDeclarations(Decls: TCSSDeclarations; var Style: TComputedStyle; const ParentStyle: TComputedStyle; GlobalVars: TDictionary<string, string> = nil); static;
    { Apply a raw "k:v;k:v" declaration block onto a copy of Base (used to resolve
      a @keyframes stop's transform/opacity/colours). }
    class function ResolveBlock(const Block: string; const Base: TComputedStyle): TComputedStyle; static;
    class procedure ExtractBgImageUrl(const Value: string; out Url: string); static;
    class function ParseColor(const S: string): TAlphaColor; static;
    class function ParseLength(const S: string; EmSize: Single = 14): Single; static;
    class procedure ParseEdgeShorthand(const S: string; var E: TEdgeValues; EmSize: Single); static;
  end;

{ Reset the deferred-calc table and set the viewport (px) for vw/vh in calc().
  The layout engine calls this before each build. }
procedure SetCalcContext(VpW, VpH: Single);
{ Set platform safe-area insets used by env(safe-area-inset-*).  Desktop and
  shells without an inset call this with zeros. }
procedure SetSafeAreaInsets(Top, Right, Bottom, Left: Single);
{ Between these two a tag's style is worked out once for the same parent style and
  sheet. A layout asks for it at every level it measures, and nothing it depends on
  changes meanwhile. They nest: End takes what Begin gave. }
function StyleMemoBegin: Int64;
procedure StyleMemoEnd(Before: Int64);
var
  StyleMemoOff: Boolean = False;     // for tests: work every style out afresh
  StylesWorkedOut: Int64 = 0;        // for tests: how many were
{ Resolve a ParseLength result: if it was a deferred %-bearing calc() marker,
  evaluate it now against PctBase; otherwise return V unchanged. }
function ResolveCalc(V, PctBase: Single): Single;

type
  { RBAC access hook: return True if the current user may see an element gated by
    `data-role`/`data-perm` (either may be ''). Injected so the portable core
    stays auth-agnostic — nil means allow everything. Tina4Auth installs it. }
  TTina4AccessCheck = function(const Role, Perm: string): Boolean;
var
  GAccessCheck: TTina4AccessCheck = nil;


const
  { ParseLength markers. A percentage p is stored as -p, except 0 < p <= 1.5,
    which would collide with LEN_AUTO (-1): those go in a reserved band at
    PCT_SMALL_BASE - p. Shrink-to-fit keywords use LEN_FIT_CONTENT, outside
    every percentage. Deferred calc() markers are <= -100000. }
  LEN_AUTO = -1;
  LEN_FIT_CONTENT = -99998;
  PCT_SMALL_BASE = -50000;

{ True when V (a ParseLength result) encodes a percentage; Pct gets it (50 = 50%). }
function LengthPct(V: Single; out Pct: Single): Boolean;

implementation

// UTF-8 encoder used by entity decoding (Delphi appended UTF-16 code units;
// FPC strings here are UTF-8 so we emit the byte sequence instead).
function LengthPct(V: Single; out Pct: Single): Boolean;
begin
  Pct := 0;
  if (V <= PCT_SMALL_BASE) and (V > PCT_SMALL_BASE - 2) then
  begin Pct := PCT_SMALL_BASE - V; Exit(True); end;
  if (V < -1.5) and (V > PCT_SMALL_BASE) then
  begin Pct := -V; Exit(True); end;
  Result := False;
end;

function CodePointToUTF8(CodePoint: Cardinal): string;
begin
  if CodePoint < $80 then
    Result := Chr(CodePoint)
  else if CodePoint < $800 then
    Result := Chr($C0 or (CodePoint shr 6)) +
              Chr($80 or (CodePoint and $3F))
  else if CodePoint < $10000 then
    Result := Chr($E0 or (CodePoint shr 12)) +
              Chr($80 or ((CodePoint shr 6) and $3F)) +
              Chr($80 or (CodePoint and $3F))
  else
    Result := Chr($F0 or (CodePoint shr 18)) +
              Chr($80 or ((CodePoint shr 12) and $3F)) +
              Chr($80 or ((CodePoint shr 6) and $3F)) +
              Chr($80 or (CodePoint and $3F));
end;

// ═══════════════════════════════════════════════════════════════════════════
// THTMLTag
// ═══════════════════════════════════════════════════════════════════════════

constructor THTMLTag.Create;
begin
  inherited;
  Style := TDictionary<string, string>.Create;
  Attributes := TDictionary<string, string>.Create;
  Children := TList<THTMLTag>.Create;
  Parent := nil;
end;

destructor THTMLTag.Destroy;
var
  I: Integer;
begin
  // Detach from our parent's Children FIRST so no stale pointer to this node
  // survives in the parent list (see the Delphi source for the incident that
  // motivated the self-detaching destructor).
  if Assigned(Parent) and Assigned(Parent.Children) then
    Parent.Children.Remove(Self);
  Parent := nil;
  // Free our children with an index walk, nulling each child's Parent first so
  // its own (now self-detaching) destructor doesn't Remove itself from this
  // very list mid-teardown — we're discarding the whole list anyway.
  for I := Children.Count - 1 downto 0 do
  begin
    Children[I].Parent := nil;
    Children[I].Free;
  end;
  Children.Free;
  Style.Free;
  Attributes.Free;
  FMemo.Free;
  inherited;
end;

function THTMLTag.GetAttribute(const Name: string; const Default: string): string;
begin
  if not Attributes.TryGetValue(Name.ToLower, Result) then
    Result := Default;
end;

function THTMLTag.HasAttribute(const Name: string): Boolean;
begin
  Result := Attributes.ContainsKey(Name.ToLower);
end;

// ═══════════════════════════════════════════════════════════════════════════
// TCSSRule / TCSSStyleSheet
// ═══════════════════════════════════════════════════════════════════════════

constructor TCSSRule.Create;
begin
  inherited;
  Declarations := TCSSDeclarations.Create;
end;

destructor TCSSRule.Destroy;
begin
  Declarations.Free;
  inherited;
end;

constructor TCSSStyleSheet.Create;
begin
  inherited;
  FRules := TObjectList<TCSSRule>.Create(True);
  FCustomProps := TDictionary<string, string>.Create;
  FRulesByKey := TObjectDictionary<string, TList<TCSSRule>>.Create([doOwnsValues]);
  FUniversalRules := TList<TCSSRule>.Create;
  FImportHrefs := TStringList.Create;
end;

destructor TCSSStyleSheet.Destroy;
begin
  FImportHrefs.Free;
  FCustomProps.Free;
  FUniversalRules.Free;
  FRulesByKey.Free;
  FRules.Free;
  inherited;
end;

procedure TCSSStyleSheet.Clear;
begin
  FRules.Clear;
  FCustomProps.Clear;
  SetLength(FMediaCustom, 0);
  SetLength(FFontFaces, 0);
  FHasMediaRules := False;
  ClearRuleIndex;
end;

procedure TCSSStyleSheet.ClearRuleIndex;
begin
  FRulesByKey.Clear;
  FUniversalRules.Clear;
end;

{ Split a selector into its simple selectors and the combinators between them.
  Combinators: descendant (whitespace), child '>', adjacent-sibling '+',
  general-sibling '~'. Combs[k] joins Parts[k] to Parts[k+1]; a symbol
  combinator overrides a tentative descendant from surrounding whitespace. }
procedure TokenizeSelector(const Sel: string; out Parts, Combs: TStringArray);
var
  i, L: Integer; ch: Char; cur, pending: string; needComb: Boolean;
begin
  SetLength(Parts, 0); SetLength(Combs, 0);
  cur := ''; pending := ''; needComb := False;
  L := Length(Sel); i := 1;
  while i <= L do
  begin
    ch := Sel[i];
    if (ch = ' ') or (ch = #9) then
    begin
      if cur <> '' then
      begin
        SetLength(Parts, Length(Parts) + 1); Parts[High(Parts)] := cur;
        cur := ''; needComb := True; pending := '';
      end;
      Inc(i); Continue;
    end;
    if (ch = '>') or (ch = '+') or (ch = '~') then
    begin
      if cur <> '' then
      begin
        SetLength(Parts, Length(Parts) + 1); Parts[High(Parts)] := cur;
        cur := ''; needComb := True; pending := '';
      end;
      case ch of
        '>': pending := 'child';
        '+': pending := 'adj';
        '~': pending := 'sib';
      end;
      Inc(i); Continue;
    end;
    // first char of a new part: emit the combinator that precedes it
    if (cur = '') and needComb then
    begin
      SetLength(Combs, Length(Combs) + 1);
      if pending = '' then Combs[High(Combs)] := 'desc' else Combs[High(Combs)] := pending;
      needComb := False; pending := '';
    end;
    cur := cur + ch;
    Inc(i);
  end;
  if cur <> '' then
  begin
    SetLength(Parts, Length(Parts) + 1); Parts[High(Parts)] := cur;
  end;
end;

procedure TCSSStyleSheet.ClassifyRule(Rule: TCSSRule);
// Compute the routing key for a rule based on its LAST selector part
// (the one that selects the tag itself; preceding parts are descendant
// constraints checked at match time). Index the rule under that key.
// Also pre-tokenize the selector so SelectorMatches doesn't repeat the
// Trim/ToLower/Split work on every call.
var
  LastPart, Rest: string;
  DotPos, HashPos, BracketPos, ColonPos, EndPos: Integer;
  List: TList<TCSSRule>;
begin
  // Pre-tokenize the selector into simple selectors + combinators (handles
  // descendant ' ', child '>', adjacent '+', general-sibling '~').
  Rule.SelectorLower := Rule.Selector.Trim.ToLower;
  TokenizeSelector(Rule.SelectorLower, Rule.SelectorParts, Rule.SelectorCombs);
  if Rule.SelectorLower.EndsWith(':before') or Rule.SelectorLower.EndsWith(':after') or
     Rule.SelectorLower.EndsWith(':first-letter') then
    FHasPseudo := True;   // covers ::before/::after/::first-letter (InjectPseudo runs)
  if Rule.SelectorLower.EndsWith(':first-letter') then
    FHasFirstLetter := True;
  if Rule.SelectorLower.EndsWith(':first-line') then
    FHasFirstLine := True;
  if Rule.SelectorLower.Contains('[value') then
    FHasValueSelectors := True;
  if (Rule.Declarations <> nil) and
     (Rule.Declarations.ContainsKey('counter-reset') or
      Rule.Declarations.ContainsKey('counter-increment') or
      Rule.Declarations.ContainsKey('counter-set')) then
    FHasCounters := True;

  // Routing key comes from the subject (last simple selector). Deriving it from
  // the tokenized subject means a symbol combinator without spaces (`div>p`)
  // still routes under its real target tag/class/id, not a bogus 'div>p' key.
  if Length(Rule.SelectorParts) = 0 then Exit;
  LastPart := Rule.SelectorParts[High(Rule.SelectorParts)];
  if LastPart = '' then Exit;

  // Strip any trailing pseudo-class / attribute selector for routing
  // purposes — the routing key is just the tag/class/id of the last
  // simple selector. The full match (incl. pseudo / attr) still runs
  // later in MatchesSingleSelector.
  ColonPos := LastPart.IndexOf(':');
  if ColonPos >= 0 then LastPart := LastPart.Substring(0, ColonPos);
  BracketPos := LastPart.IndexOf('[');
  if BracketPos >= 0 then LastPart := LastPart.Substring(0, BracketPos);

  HashPos := LastPart.IndexOf('#');
  DotPos := LastPart.IndexOf('.');

  if (HashPos >= 0) and ((DotPos < 0) or (HashPos < DotPos)) then
  begin
    // ID first: '#X' or 'tag#X'. Routing key = '#X'.
    Rest := LastPart.Substring(HashPos + 1);
    EndPos := Rest.IndexOfAny(['.']);
    if EndPos >= 0 then Rest := Rest.Substring(0, EndPos);
    Rule.RoutingKey := '#' + Rest.ToLower;
  end
  else if DotPos >= 0 then
  begin
    // Class first: '.X', 'tag.X', '.X.Y'. Routing key = '.X' (first class).
    Rest := LastPart.Substring(DotPos + 1);
    EndPos := Rest.IndexOfAny(['.', '#']);
    if EndPos >= 0 then Rest := Rest.Substring(0, EndPos);
    Rule.RoutingKey := '.' + Rest.ToLower;
  end
  else if (LastPart <> '') and (LastPart <> '*') then
  begin
    // Plain tag: 'div', 'p'. Lowercase since HTML is case-insensitive.
    Rule.RoutingKey := LastPart.ToLower;
  end
  else
    Rule.RoutingKey := '';

  if Rule.RoutingKey = '' then
    FUniversalRules.Add(Rule)
  else
  begin
    if not FRulesByKey.TryGetValue(Rule.RoutingKey, List) then
    begin
      List := TList<TCSSRule>.Create;
      FRulesByKey.Add(Rule.RoutingKey, List);
    end;
    List.Add(Rule);
  end;
end;

{ Does the renderer support a given `prop: value` declaration? Used by @supports.
  We support a broad range, so the honest answer is "yes" except for the features
  that genuinely need the offscreen-compositing / 3D subsystems we don't have. }
function CSSSupportsDecl(const Prop, Val: string): Boolean;
var p, v: string;
begin
  p := LowerCase(Trim(Prop));
  v := LowerCase(Trim(Val));
  // mask-image, background-blend-mode, perspective, transform-style:preserve-3d
  // and 3D transforms (single-element projection + 3D scenes on the desktop and
  // mobile shells) are all supported now.
  Result := True;
end;

{ Evaluate a CSS @supports condition string (feature queries joined by
  and/or/not, each test parenthesised). Unknown constructs (selector(), etc.)
  degrade to False. }
function EvalSupportsCond(const Cond: string): Boolean;
var S, L, R, inner, prop, val: string; cp: Integer;

  // split S at the first top-level (paren-depth 0) occurrence of Op
  function TopSplit(const Str, Op: string; out Lhs, Rhs: string): Boolean;
  var i, depth: Integer;
  begin
    Result := False; depth := 0; i := 1;
    while i <= Length(Str) - Length(Op) + 1 do
    begin
      if Str[i] = '(' then Inc(depth)
      else if Str[i] = ')' then Dec(depth)
      else if (depth = 0) and (LowerCase(Copy(Str, i, Length(Op))) = Op) then
      begin
        Lhs := Trim(Copy(Str, 1, i - 1));
        Rhs := Trim(Copy(Str, i + Length(Op), MaxInt));
        Exit(True);
      end;
      Inc(i);
    end;
  end;

begin
  S := Trim(Cond);
  if S = '' then Exit(False);
  if TopSplit(S, ' or ', L, R) then Exit(EvalSupportsCond(L) or EvalSupportsCond(R));
  if TopSplit(S, ' and ', L, R) then Exit(EvalSupportsCond(L) and EvalSupportsCond(R));
  if LowerCase(Copy(S, 1, 4)) = 'not ' then Exit(not EvalSupportsCond(Trim(Copy(S, 5, MaxInt))));
  // strip one layer of parens
  if (Length(S) >= 2) and (S[1] = '(') and (S[Length(S)] = ')') then
  begin
    inner := Trim(Copy(S, 2, Length(S) - 2));
    // a bare "prop: value" (no boolean ops, not itself parenthesised)
    if (inner <> '') and (inner[1] <> '(') and (Pos(':', inner) > 0)
       and (Pos(' and ', inner) = 0) and (Pos(' or ', inner) = 0)
       and (LowerCase(Copy(inner, 1, 4)) <> 'not ') then
    begin
      cp := Pos(':', inner);
      prop := Trim(Copy(inner, 1, cp - 1));
      val := Trim(Copy(inner, cp + 1, MaxInt));
      Exit(CSSSupportsDecl(prop, val));
    end
    else Exit(EvalSupportsCond(inner)); // nested condition
  end;
  Result := False; // selector(...) and other unknowns degrade to unsupported
end;

{ Pull the URL out of an "@import ..." statement body (the text after @import,
  before its ';'): url(...) or a "..." / '...' string, ignoring a trailing media
  query. '' if none. }
function ExtractImportUrl(const Stmt: string): string;
var t: string; p, q: Integer; qc: Char;
begin
  Result := '';
  t := Trim(Copy(Stmt, Length('@import') + 1, MaxInt));
  if t = '' then Exit;
  if LowerCase(Copy(t, 1, 4)) = 'url(' then
  begin
    p := Pos('(', t); q := Pos(')', t);
    if (p > 0) and (q > p) then t := Trim(Copy(t, p + 1, q - p - 1));
  end;
  if t = '' then Exit;
  if (t[1] = '"') or (t[1] = '''') then
  begin
    qc := t[1]; q := 0;
    for p := 2 to Length(t) do if t[p] = qc then begin q := p; Break; end;
    if q > 1 then Result := Copy(t, 2, q - 2);
  end
  else
  begin
    p := Pos(' ', t);                      // bare token up to a space / media query
    if p > 0 then Result := Copy(t, 1, p - 1) else Result := t;
  end;
  Result := Trim(Result);
end;

procedure TCSSStyleSheet.ParseCSS(const CSSText: string);
var S, low, url: string; I, EndComment, semi, cut: Integer;
begin
  // Strip CSS comments /* ... */
  S := CSSText;
  I := S.IndexOf('/*');
  while I >= 0 do
  begin
    EndComment := S.IndexOf('*/', I + 2);
    if EndComment >= 0 then S := S.Remove(I, EndComment - I + 2)
    else S := S.Remove(I);
    I := S.IndexOf('/*');
  end;
  // @import "sheet.css"; / @import url(sheet.css) media; — record the URL (host
  // fetches + AddCSS's it) and strip the statement, which has no {} block so the
  // brace parser below can't see it.
  low := LowerCase(S);
  I := low.IndexOf('@import');
  while I >= 0 do
  begin
    semi := S.IndexOf(';', I);
    if semi < 0 then semi := Length(S);
    url := ExtractImportUrl(S.Substring(I, semi - I));
    if (url <> '') and (FImportHrefs <> nil) then FImportHrefs.Add(url);
    cut := semi - I + 1;
    if I + cut > Length(S) then cut := Length(S) - I;
    S := S.Remove(I, cut);
    low := LowerCase(S);
    I := low.IndexOf('@import');
  end;
  ParseBlock(S, '');
end;

{ Parse a block of rules. MediaCond (if non-empty) is stamped on every rule and
  scopes its :root custom props, so @media blocks recurse in with their query. }
procedure TCSSStyleSheet.ParseBlock(const CSSText, MediaCond: string);
var
  S, SelectorPart, DeclBlock, DeclStr: string;
  BraceStart, BraceEnd, I: Integer;
  Rule: TCSSRule;
  Decls: TStringArray;
  Selectors: TStringArray;
  Depth, J: Integer;
  SelStr, TrimmedSel, SelLowerTmp: string;
  IsGlobalScope: Boolean;
  D, PropName, PropVal, RestStr, InnerCond: string;
  ColonPos, ColonPos2: Integer;
begin
  S := CSSText;
  I := 0;
  while I < Length(S) do
  begin
    // Find opening brace
    BraceStart := S.IndexOf('{', I);
    if BraceStart < 0 then Break;

    // Find matching closing brace
    BraceEnd := S.IndexOf('}', BraceStart + 1);
    if BraceEnd < 0 then Break;

    SelectorPart := S.Substring(I, BraceStart - I).Trim;
    DeclBlock := S.Substring(BraceStart + 1, BraceEnd - BraceStart - 1).Trim;

    // @rules: find the matching '}' by counting nesting (blocks nest rules).
    if SelectorPart.StartsWith('@') then
    begin
      Depth := 1;
      J := BraceStart + 1;
      while (J < Length(S)) and (Depth > 0) do
      begin
        if S.Chars[J] = '{' then Inc(Depth)
        else if S.Chars[J] = '}' then Dec(Depth);
        Inc(J);
      end;
      // @media: recurse into the inner rules, tagged with the query. Other
      // @rules (keyframes/font-face/supports/import) are still skipped.
      if SelectorPart.ToLower.StartsWith('@media') then
      begin
        FHasMediaRules := True;
        InnerCond := Trim(Copy(SelectorPart, 7, MaxInt));       // after "@media"
        // inner block content between BraceStart+1 and the matching close (J-1)
        ParseBlock(S.Substring(BraceStart + 1, (J - 1) - (BraceStart + 1)),
          Trim(InnerCond));
      end
      else if SelectorPart.ToLower.StartsWith('@supports') then
      begin
        // evaluate the feature query; recurse into the block only if supported,
        // carrying any enclosing @media condition through unchanged
        if EvalSupportsCond(Trim(Copy(SelectorPart, 10, MaxInt))) then
          ParseBlock(S.Substring(BraceStart + 1, (J - 1) - (BraceStart + 1)), MediaCond);
      end
      else if SelectorPart.ToLower.StartsWith('@font-face') then
        ParseFontFace(DeclBlock)   // capture font-family + src url for download
      else if SelectorPart.ToLower.StartsWith('@keyframes') then
        ParseKeyframes(Trim(Copy(SelectorPart, 11, MaxInt)),
          S.Substring(BraceStart + 1, (J - 1) - (BraceStart + 1)));
      I := J;
      Continue;
    end;

    // Parse declarations
    if (SelectorPart <> '') and (DeclBlock <> '') then
    begin
      // Handle comma-separated selectors: "h1, h2, h3 { ... }"
      Selectors := SelectorPart.Split([',']);
      Decls := DeclBlock.Split([';']);

      for SelStr in Selectors do
      begin
        TrimmedSel := SelStr.Trim;
        if TrimmedSel = '' then Continue;

        Rule := TCSSRule.Create;
        Rule.Selector := TrimmedSel;
        Rule.MediaCond := MediaCond;   // '' unless inside an @media block

        // Check if this is a :root or * selector (global custom properties). A
        // :root qualified by a pseudo/attribute (e.g. `:root:not([data-theme])`)
        // counts as global ONLY inside an @media block — there the query gates it
        // (prefers-color-scheme theme swaps). A bare `:root[data-theme=light]` must
        // NOT be global: it should apply only when the root carries that attribute,
        // so treating it as unconditional would clobber the default :root tokens.
        IsGlobalScope := SameText(TrimmedSel, ':root') or (TrimmedSel = '*')
          or ((MediaCond <> '') and
              (TrimmedSel.ToLower.StartsWith(':root:') or TrimmedSel.ToLower.StartsWith(':root[')));

        for D in Decls do
        begin
          DeclStr := D.Trim;
          if DeclStr = '' then Continue;
          // Delphi used DeclStr.Split([':'], 2), which TRUNCATES at the 2nd
          // delimiter (remainder lost). Replicate that exact semantics.
          ColonPos := DeclStr.IndexOf(':');
          if ColonPos >= 0 then
          begin
            PropName := DeclStr.Substring(0, ColonPos).Trim.ToLower;
            RestStr := DeclStr.Substring(ColonPos + 1);
            ColonPos2 := RestStr.IndexOf(':');
            if ColonPos2 >= 0 then
              PropVal := RestStr.Substring(0, ColonPos2).Trim
            else
              PropVal := RestStr.Trim;
            // Strip !important (we don't track priority yet but must strip for parsing)
            if PropVal.EndsWith('!important') then
              PropVal := PropVal.Substring(0, PropVal.Length - 10).Trim;
            // Collect CSS custom properties (--var-name) from :root as globals.
            // Inside @media, they become conditional overrides (dark-mode themes).
            if PropName.StartsWith('--') then
            begin
              if IsGlobalScope and (MediaCond = '') then
                FCustomProps.AddOrSetValue(PropName, PropVal)
              else if IsGlobalScope then
              begin
                SetLength(FMediaCustom, Length(FMediaCustom) + 1);
                FMediaCustom[High(FMediaCustom)].Cond := MediaCond;
                FMediaCustom[High(FMediaCustom)].Name := PropName;
                FMediaCustom[High(FMediaCustom)].Val := PropVal;
              end
              else
                Rule.Declarations.AddOrSetValue(PropName, PropVal);
            end
            else
              Rule.Declarations.AddOrSetValue(PropName, PropVal);
          end;
        end;

        if Rule.Declarations.Count > 0 then
        begin
          Rule.SourceOrder := FRules.Count;
          FRules.Add(Rule);
          ClassifyRule(Rule);
          // Note any interactive pseudo-class so the renderer can skip
          // mouse-tracking when no rule needs it.
          SelLowerTmp := TrimmedSel.ToLower;
          if (Pos(':hover', SelLowerTmp) > 0) or
             (Pos(':active', SelLowerTmp) > 0) or
             (Pos(':focus', SelLowerTmp) > 0) or
             (Pos(':checked', SelLowerTmp) > 0) then
            FHasInteractiveSelectors := True;
        end
        else
        begin
          if Assigned(FOnParseError) then
            FOnParseError(Self, TrimmedSel,
              'rule produced no parsable declarations');
          Rule.Free;
        end;
      end;
    end;

    I := BraceEnd + 1;
  end;
end;

procedure TCSSStyleSheet.AddCSS(const CSSText: string);
begin
  ParseCSS(CSSText);
end;

procedure TCSSStyleSheet.SetMediaContext(ViewportW: Single; Dark: Boolean);
begin
  FMediaW := ViewportW;
  FMediaH := 0;                     // height unknown: orientation/height features match
  FMediaDark := Dark;
end;

procedure TCSSStyleSheet.SetMediaContext(ViewportW, ViewportH: Single; Dark: Boolean);
begin
  FMediaW := ViewportW;
  FMediaH := ViewportH;
  FMediaDark := Dark;
end;

{ Extract the first url(...) target from a `src:` declaration. Handles the CSS
  forms  src: url("x.ttf")  |  url('x.ttf') format('truetype')  |  url(x.ttf) .
  Data: URIs and local(...) names are skipped (we only fetch real URLs). }
function ExtractFontSrcUrl(const Src: string): string;
var
  p, q: Integer;
  raw: string;
begin
  Result := '';
  p := Pos('url(', LowerCase(Src));
  if p <= 0 then Exit;
  p := p + 4;                          // past "url("
  q := p;
  while (q <= Length(Src)) and (Src[q] <> ')') do Inc(q);
  raw := Trim(Copy(Src, p, q - p));
  // strip matching quotes
  if (Length(raw) >= 2) and ((raw[1] = '"') or (raw[1] = '''')) then
    raw := Copy(raw, 2, Length(raw) - 2);
  Result := Trim(raw);
end;

procedure TCSSStyleSheet.ParseFontFace(const DeclBlock: string);
var
  Decls: TStringArray;
  D, PropName, PropVal, Fam, Url: string;
  ColonPos, I: Integer;
begin
  Fam := '';
  Url := '';
  Decls := DeclBlock.Split([';']);
  for D in Decls do
  begin
    ColonPos := Pos(':', D);
    if ColonPos <= 0 then Continue;
    PropName := LowerCase(Trim(Copy(D, 1, ColonPos - 1)));
    PropVal := Trim(Copy(D, ColonPos + 1, MaxInt));
    if PropName = 'font-family' then
    begin
      Fam := PropVal;
      // dequote
      if (Length(Fam) >= 2) and ((Fam[1] = '"') or (Fam[1] = '''')) then
        Fam := Copy(Fam, 2, Length(Fam) - 2);
      Fam := Trim(Fam);
    end
    else if PropName = 'src' then
      Url := ExtractFontSrcUrl(PropVal);
  end;
  if (Fam = '') or (Url = '') then Exit;
  // de-dup on (family,url)
  for I := 0 to High(FFontFaces) do
    if SameText(FFontFaces[I].Family, Fam) and (FFontFaces[I].Url = Url) then Exit;
  SetLength(FFontFaces, Length(FFontFaces) + 1);
  FFontFaces[High(FFontFaces)].Family := Fam;
  FFontFaces[High(FFontFaces)].Url := Url;
end;

procedure TCSSStyleSheet.ParseKeyframes(const Name, Inner: string);
var
  n, ki, kj, braceOpen, braceClose, p: Integer;
  sel, decls, tok: string;
  off, tmpO: Single; tmpB: string;
  parts: TStringArray;
begin
  n := Length(FKeyframes); SetLength(FKeyframes, n + 1);
  FKeyframes[n].Name := LowerCase(Trim(Name));
  p := 1;
  while p <= Length(Inner) do
  begin
    braceOpen := Pos('{', Inner, p);
    if braceOpen = 0 then Break;
    sel := Trim(Copy(Inner, p, braceOpen - p));
    braceClose := Pos('}', Inner, braceOpen + 1);
    if braceClose = 0 then Break;
    decls := Trim(Copy(Inner, braceOpen + 1, braceClose - braceOpen - 1));
    parts := sel.Split([',']);
    for tok in parts do
    begin
      sel := Trim(LowerCase(tok));
      if sel = 'from' then off := 0
      else if sel = 'to' then off := 1
      else if sel.EndsWith('%') then off := StrToFloatDef(Copy(sel, 1, Length(sel) - 1), 0) / 100
      else Continue;
      ki := Length(FKeyframes[n].Offsets);
      SetLength(FKeyframes[n].Offsets, ki + 1);
      SetLength(FKeyframes[n].Blocks, ki + 1);
      FKeyframes[n].Offsets[ki] := off;
      FKeyframes[n].Blocks[ki] := decls;
    end;
    p := braceClose + 1;
  end;
  // sort stops by offset (insertion sort — few stops)
  for ki := 1 to High(FKeyframes[n].Offsets) do
  begin
    tmpO := FKeyframes[n].Offsets[ki]; tmpB := FKeyframes[n].Blocks[ki];
    kj := ki;
    while (kj > 0) and (FKeyframes[n].Offsets[kj - 1] > tmpO) do
    begin
      FKeyframes[n].Offsets[kj] := FKeyframes[n].Offsets[kj - 1];
      FKeyframes[n].Blocks[kj] := FKeyframes[n].Blocks[kj - 1];
      Dec(kj);
    end;
    FKeyframes[n].Offsets[kj] := tmpO; FKeyframes[n].Blocks[kj] := tmpB;
  end;
end;

function TCSSStyleSheet.KeyframeStops(const Name: string; out Offsets: TArray<Single>;
  out Blocks: TArray<string>): Boolean;
var i, k: Integer; nm: string;
begin
  Result := False;
  nm := LowerCase(Trim(Name));
  for i := 0 to High(FKeyframes) do
    if FKeyframes[i].Name = nm then
    begin
      SetLength(Offsets, Length(FKeyframes[i].Offsets));
      SetLength(Blocks, Length(FKeyframes[i].Blocks));
      for k := 0 to High(FKeyframes[i].Offsets) do
      begin Offsets[k] := FKeyframes[i].Offsets[k]; Blocks[k] := FKeyframes[i].Blocks[k]; end;
      Exit(Length(Offsets) > 0);
    end;
end;

function TCSSStyleSheet.FontFaceCount: Integer;
begin
  Result := Length(FFontFaces);
end;

procedure TCSSStyleSheet.GetFontFace(Index: Integer; out Family, Url: string);
begin
  Family := '';
  Url := '';
  if (Index < 0) or (Index > High(FFontFaces)) then Exit;
  Family := FFontFaces[Index].Family;
  Url := FFontFaces[Index].Url;
end;

{ px value after the ':' in a media feature like "min-width: 768px". }
function MediaPx(const Feature: string): Single;
var p: Integer; s: string;
begin
  Result := 0;
  p := Pos(':', Feature);
  if p <= 0 then Exit;
  s := Trim(Copy(Feature, p + 1, MaxInt));
  s := StringReplace(s, 'px', '', [rfReplaceAll, rfIgnoreCase]);
  Result := StrToFloatDef(Trim(s), 0);
end;

function TCSSStyleSheet.MatchesMedia(const Cond: string): Boolean;
var c, part: string; parts: TStringArray; k: Integer;
begin
  Result := True;
  if Trim(Cond) = '' then Exit;
  c := LowerCase(Cond);
  c := StringReplace(c, ' and ', '&', [rfReplaceAll]);
  c := StringReplace(c, '(', '', [rfReplaceAll]);
  c := StringReplace(c, ')', '', [rfReplaceAll]);
  parts := c.Split(['&']);
  for k := 0 to High(parts) do
  begin
    part := Trim(parts[k]);
    if (part = '') or (part = 'screen') or (part = 'all') then Continue;
    if part = 'print' then Exit(False);             // we render to a screen
    if Pos('prefers-color-scheme', part) > 0 then
    begin
      if Pos('dark', part) > 0 then begin if not FMediaDark then Exit(False); end
      else if Pos('light', part) > 0 then begin if FMediaDark then Exit(False); end;
      Continue;
    end;
    // orientation: landscape when wider than tall (CSS: width > height).
    // Needs the viewport height; without it, stay permissive.
    if Pos('orientation', part) > 0 then
    begin
      if FMediaH > 0 then
        if Pos('landscape', part) > 0 then begin if FMediaW <= FMediaH then Exit(False); end
        else if Pos('portrait', part) > 0 then begin if FMediaW > FMediaH then Exit(False); end;
      Continue;
    end;
    if Pos('min-height', part) > 0 then
    begin if (FMediaH > 0) and (FMediaH < MediaPx(part)) then Exit(False); Continue; end;
    if Pos('max-height', part) > 0 then
    begin if (FMediaH > 0) and (FMediaH > MediaPx(part)) then Exit(False); Continue; end;
    if Pos('min-width', part) > 0 then
    begin if FMediaW < MediaPx(part) then Exit(False); Continue; end;
    if Pos('max-width', part) > 0 then
    begin if FMediaW > MediaPx(part) then Exit(False); Continue; end;
    // unknown feature → permissive (never drop styles we don't understand)
  end;
end;

function TCSSStyleSheet.ResolveVar(const Value: string): string;
var
  VarStart, VarEnd, CommaPos: Integer;
  VarExpr, VarName, Fallback, Resolved: string;
begin
  Result := Value;
  // Resolve all var() references in the value
  VarStart := Result.IndexOf('var(');
  while VarStart >= 0 do
  begin
    // Find matching closing paren
    VarEnd := Result.IndexOf(')', VarStart + 4);
    if VarEnd < 0 then Break;
    VarExpr := Result.Substring(VarStart + 4, VarEnd - VarStart - 4).Trim;
    // Check for fallback: var(--name, fallback)
    CommaPos := VarExpr.IndexOf(',');
    if CommaPos >= 0 then
    begin
      VarName := VarExpr.Substring(0, CommaPos).Trim;
      Fallback := VarExpr.Substring(CommaPos + 1).Trim;
    end
    else
    begin
      VarName := VarExpr;
      Fallback := '';
    end;
    // Look up the custom property
    if FCustomProps.TryGetValue(VarName, Resolved) then
    begin
      // Recursively resolve if the value itself contains var()
      if Resolved.Contains('var(') then
        Resolved := ResolveVar(Resolved);
      Result := Result.Substring(0, VarStart) + Resolved + Result.Substring(VarEnd + 1);
    end
    else if Fallback <> '' then
      Result := Result.Substring(0, VarStart) + Fallback + Result.Substring(VarEnd + 1)
    else
      Break; // Can't resolve, leave as-is
    VarStart := Result.IndexOf('var(');
  end;
end;

function TCSSStyleSheet.ResolveVarWith(const Value: string;
  Props: TDictionary<string, string>): string;
var
  VarStart, VarEnd, CommaPos: Integer;
  VarExpr, VarName, Fallback, Resolved: string;
begin
  Result := Value;
  VarStart := Result.IndexOf('var(');
  while VarStart >= 0 do
  begin
    VarEnd := Result.IndexOf(')', VarStart + 4);
    if VarEnd < 0 then Break;
    VarExpr := Result.Substring(VarStart + 4, VarEnd - VarStart - 4).Trim;
    CommaPos := VarExpr.IndexOf(',');
    if CommaPos >= 0 then
    begin
      VarName := VarExpr.Substring(0, CommaPos).Trim;
      Fallback := VarExpr.Substring(CommaPos + 1).Trim;
    end
    else
    begin
      VarName := VarExpr;
      Fallback := '';
    end;
    if Props.TryGetValue(VarName, Resolved) then
    begin
      if Resolved.Contains('var(') then
        Resolved := ResolveVarWith(Resolved, Props);
      Result := Result.Substring(0, VarStart) + Resolved + Result.Substring(VarEnd + 1);
    end
    else if Fallback <> '' then
      Result := Result.Substring(0, VarStart) + Fallback + Result.Substring(VarEnd + 1)
    else
      Break;
    VarStart := Result.IndexOf('var(');
  end;
end;

// Unit-level specificity so the sort comparator (a plain function in FPC —
// no anonymous methods in 3.2.2) can share it with the method.
function SelectorSpecificityOf(const Selector: string): Integer;
var
  S, T, P: string;
  C: Char;
  Parts: TStringArray;
begin
  // Simple specificity: ID=100, class/attr=10, tag=1
  Result := 0;
  S := Selector;
  for C in S do
  begin
    if C = '#' then Inc(Result, 100)
    else if C = '.' then Inc(Result, 10);
  end;
  // Count tag-level selectors (parts that don't start with # or .)
  Parts := S.Split([' ']);
  for P in Parts do
  begin
    T := P.Trim;
    if (T <> '') and not T.StartsWith('#') and not T.StartsWith('.') and not T.StartsWith(':') then
      Inc(Result, 1);
  end;
end;

function TCSSStyleSheet.SelectorSpecificity(const Selector: string): Integer;
begin
  Result := SelectorSpecificityOf(Selector);
end;

// FPC 3.2.4 and trunk (3.3.1+) have Generics.Defaults' comparison function take
// const where 3.2.2 has constref; guard so the engine builds on all three
// (Homebrew ships 3.2.4, the watchOS target needs trunk).
function CompareCSSRules({$if defined(FPC_FULLVERSION) and (FPC_FULLVERSION >= 30204)}const{$else}constref{$endif} A, B: TCSSRule): Integer;
begin
  Result := SelectorSpecificityOf(A.Selector) - SelectorSpecificityOf(B.Selector);
  if Result = 0 then
    Result := A.SourceOrder - B.SourceOrder;
end;

{ The previous element sibling of Tag (skipping #text and injected pseudo
  nodes), or nil. Used by the +/~ combinators. }
function PrevElementSibling(Tag: THTMLTag): THTMLTag;
var p, c: THTMLTag; i, idx: Integer;
begin
  Result := nil;
  p := Tag.Parent;
  if p = nil then Exit;
  idx := -1;
  for i := 0 to p.Children.Count - 1 do
    if p.Children[i] = Tag then begin idx := i; Break; end;
  if idx < 0 then Exit;
  for i := idx - 1 downto 0 do
  begin
    c := p.Children[i];
    if (c.TagName <> '#text') and not c.TagName.StartsWith('tina4::') then Exit(c);
  end;
end;

{ 1-based position of Tag among its element siblings (skipping #text and
  injected tina4:: pseudo nodes). SameType restricts the count/position to
  siblings sharing Tag's tag name (for :*-of-type). Total returns the sibling
  count under the same filter. A parentless tag counts as the only child. }
function StructuralChildPos(Tag: THTMLTag; SameType: Boolean; out Total: Integer): Integer;
var p, c: THTMLTag; i: Integer;
begin
  Total := 0; Result := 0;
  p := Tag.Parent;
  if p = nil then begin Total := 1; Exit(1); end;
  for i := 0 to p.Children.Count - 1 do
  begin
    c := p.Children[i];
    if (c.TagName = '#text') or c.TagName.StartsWith('tina4::') then Continue;
    if SameType and not SameText(c.TagName, Tag.TagName) then Continue;
    Inc(Total);
    if c = Tag then Result := Total;
  end;
  if Result = 0 then Result := 1;   // defensive (Tag not found under parent)
end;

{ Match a 1-based index against an An+B expression (`2n+1`, `odd`, `even`,
  `3`, `n`, `-n+3`). Matches when some k>=0 gives Idx = a*k + b. }
function MatchNthExpr(Idx: Integer; const Arg: string): Boolean;
var s, nn: string; a, b, np, k: Integer;
begin
  s := StringReplace(LowerCase(Trim(Arg)), ' ', '', [rfReplaceAll]);
  if s = 'odd' then begin a := 2; b := 1; end
  else if s = 'even' then begin a := 2; b := 0; end
  else
  begin
    np := Pos('n', s);
    if np = 0 then
    begin
      a := 0;
      nn := s; if (nn <> '') and (nn[1] = '+') then Delete(nn, 1, 1);
      b := StrToIntDef(nn, 0);
    end
    else
    begin
      nn := Copy(s, 1, np - 1);
      if (nn = '') or (nn = '+') then a := 1
      else if nn = '-' then a := -1
      else a := StrToIntDef(nn, 0);
      nn := Copy(s, np + 1, Length(s));
      if (nn <> '') and (nn[1] = '+') then Delete(nn, 1, 1);
      b := StrToIntDef(nn, 0);
    end;
  end;
  if a = 0 then Exit(Idx = b);
  if ((Idx - b) mod a) <> 0 then Exit(False);
  k := (Idx - b) div a;
  Result := k >= 0;
end;

{ Evaluate one structural pseudo-class (name like ':nth-child', arg like
  '2n+1') against Tag. Unknown names return True (already filtered earlier). }
function MatchesStructural(const Name, Arg: string; Tag: THTMLTag): Boolean;
var pos, total: Integer;
begin
  if Name = ':first-child' then
    begin StructuralChildPos(Tag, False, total); Result := StructuralChildPos(Tag, False, total) = 1; end
  else if Name = ':last-child' then
    begin pos := StructuralChildPos(Tag, False, total); Result := pos = total; end
  else if Name = ':only-child' then
    begin StructuralChildPos(Tag, False, total); Result := total = 1; end
  else if Name = ':first-of-type' then
    begin Result := StructuralChildPos(Tag, True, total) = 1; end
  else if Name = ':last-of-type' then
    begin pos := StructuralChildPos(Tag, True, total); Result := pos = total; end
  else if Name = ':only-of-type' then
    begin StructuralChildPos(Tag, True, total); Result := total = 1; end
  else if Name = ':nth-child' then
    begin pos := StructuralChildPos(Tag, False, total); Result := MatchNthExpr(pos, Arg); end
  else if Name = ':nth-last-child' then
    begin pos := StructuralChildPos(Tag, False, total); Result := MatchNthExpr(total - pos + 1, Arg); end
  else if Name = ':nth-of-type' then
    begin pos := StructuralChildPos(Tag, True, total); Result := MatchNthExpr(pos, Arg); end
  else if Name = ':nth-last-of-type' then
    begin pos := StructuralChildPos(Tag, True, total); Result := MatchNthExpr(total - pos + 1, Arg); end
  else
    Result := True;
end;

function MatchesSingleSelector(const Sel: string; Tag: THTMLTag): Boolean;
var
  SelTag, SelId: string;
  RequireHover, RequireActive, RequireFocus, RequireChecked: Boolean;
  S, Suffix, Inner, V, TagClass, TagId, ClsPart: string;
  ColonIdx, BracketStart, BracketEnd, EqIdx: Integer;
  AttrChecks: array of TPair<string, string>;
  APair, Check: TPair<string, string>;
  StructChecks: array of TPair<string, string>;
  SPair: TPair<string, string>;
  PName, PArg: string;
  ParenPos: Integer;
  NotChecks: array of string;
  NotInner, NC: string;
  NotStart, NotJ, NotDepth: Integer;
  Classes, SelClasses: TStringArray;
  Found: Boolean;
  PScan, PEnd, ci2: Integer;
  DelimCh: Char; Tok: string;
begin
  Result := False;
  if not Assigned(Tag) or (Tag.TagName = '#text') or (Tag.TagName = 'root') then
    Exit;
  SetLength(StructChecks, 0);
  SetLength(NotChecks, 0);

  // Parse selector into tag, class, id parts
  // e.g., "div.container#main" -> tag=div, class=container, id=main
  SelTag := '';
  SelId := '';
  RequireHover := False;
  RequireActive := False;
  RequireFocus := False;
  RequireChecked := False;
  SetLength(AttrChecks, 0);

  S := Sel;

  // Extract :not(...) segments first, paren-aware — the inner selector may
  // carry its own ':' (e.g. :not(:last-child)) that would derail the suffix
  // scanner below. Each becomes a negation: the tag must NOT match the inner.
  if S.ToLower.IndexOf(':not(') >= 0 then
  begin
    while True do
    begin
      NotStart := S.ToLower.IndexOf(':not(');
      if NotStart < 0 then Break;
      NotDepth := 1; NotJ := NotStart + 5;   // first char after '('
      while (NotJ < Length(S)) and (NotDepth > 0) do
      begin
        if S.Chars[NotJ] = '(' then Inc(NotDepth)
        else if S.Chars[NotJ] = ')' then Dec(NotDepth);
        if NotDepth = 0 then Break;
        Inc(NotJ);
      end;
      NotInner := S.Substring(NotStart + 5, NotJ - (NotStart + 5)).Trim;
      if NotInner <> '' then
      begin
        SetLength(NotChecks, Length(NotChecks) + 1);
        NotChecks[High(NotChecks)] := NotInner;
      end;
      S := S.Remove(NotStart, NotJ - NotStart + 1);   // drop the ':not(...)'
    end;
  end;

  // Fast path: most CSS selectors are pure tag/class/id and contain
  // neither `:` nor `[`. Skip the pseudo-class suffix scan and the
  // attribute-selector scan entirely in that case.
  if S.IndexOf(':') >= 0 then
  begin
    // Strip recognised pseudo-class suffixes (`:hover`, `:active`,
    // `:focus`). Unknown pseudo-classes (`:not(...)`, `:nth-child()`)
    // are left embedded — they'll fail the class/tag compare below
    // and produce a no-match without bringing down the surrounding
    // stylesheet.
    while True do
    begin
      ColonIdx := S.LastIndexOf(':');
      if ColonIdx <= 0 then Break;
      Suffix := S.Substring(ColonIdx).ToLower;
      if Suffix = ':hover' then begin RequireHover := True; S := S.Substring(0, ColonIdx); end
      else if Suffix = ':active' then begin RequireActive := True; S := S.Substring(0, ColonIdx); end
      else if Suffix = ':focus' then begin RequireFocus := True; S := S.Substring(0, ColonIdx); end
      else if Suffix = ':checked' then begin RequireChecked := True; S := S.Substring(0, ColonIdx); end
      else
      begin
        // Structural pseudo-classes: :first-child, :last-child, :only-child,
        // :nth-child(An+B), :nth-last-child, and the *-of-type variants. Split
        // an optional (arg); an unrecognised name breaks (left embedded => no
        // match, as before), keeping an unknown pseudo from matching wrongly.
        PName := Suffix; PArg := '';
        ParenPos := PName.IndexOf('(');
        if ParenPos >= 0 then
        begin
          PArg := PName.Substring(ParenPos + 1);
          if PArg.EndsWith(')') then PArg := PArg.Substring(0, PArg.Length - 1);
          PName := PName.Substring(0, ParenPos);
        end;
        if (PName = ':first-child') or (PName = ':last-child') or (PName = ':only-child') or
           (PName = ':first-of-type') or (PName = ':last-of-type') or (PName = ':only-of-type') or
           (PName = ':nth-child') or (PName = ':nth-last-child') or
           (PName = ':nth-of-type') or (PName = ':nth-last-of-type') then
        begin
          SPair.Key := PName; SPair.Value := PArg;
          SetLength(StructChecks, Length(StructChecks) + 1);
          StructChecks[High(StructChecks)] := SPair;
          S := S.Substring(0, ColonIdx);
        end
        else Break;
      end;
    end;
  end;

  if S.IndexOf('[') >= 0 then
  begin
    // Strip attribute selectors `[name]` (presence) and `[name="value"]`
    // (exact-match). Other operators (`~=`, `^=`, `$=`, `*=`) aren't
    // honoured; they'll fall through to a no-match.
    while True do
    begin
      BracketStart := S.IndexOf('[');
      if BracketStart < 0 then Break;
      BracketEnd := S.IndexOf(']', BracketStart + 1);
      if BracketEnd < 0 then Break;
      Inner := S.Substring(BracketStart + 1, BracketEnd - BracketStart - 1).Trim;
      EqIdx := Inner.IndexOf('=');
      if EqIdx > 0 then
      begin
        APair.Key := Inner.Substring(0, EqIdx).Trim.ToLower;
        V := Inner.Substring(EqIdx + 1).Trim;
        if (V.Length >= 2) and ((V.Chars[0] = '"') or (V.Chars[0] = '''')) then
          V := V.Substring(1, V.Length - 2);
        APair.Value := V;
      end
      else
      begin
        APair.Key := Inner.ToLower;
        APair.Value := #1#1;  // sentinel meaning "presence only"
      end;
      SetLength(AttrChecks, Length(AttrChecks) + 1);
      AttrChecks[High(AttrChecks)] := APair;
      // Remove the [...] segment from S
      S := S.Remove(BracketStart, BracketEnd - BracketStart + 1);
    end;
  end;
  // S is now a compound selector — a tag (optional) followed by any number of
  // .class and #id simple selectors in any order (e.g. `div.a.b#main`, `.dot.on`).
  // Scan it: the leading run up to the first '.'/'#' is the tag, then each
  // '.'/'#' segment is a required class / id. ALL listed classes must be present.
  SetLength(SelClasses, 0);
  PScan := 0;
  while (PScan < Length(S)) and (S.Chars[PScan] <> '.') and (S.Chars[PScan] <> '#') do
    Inc(PScan);
  SelTag := S.Substring(0, PScan);
  while PScan < Length(S) do
  begin
    DelimCh := S.Chars[PScan]; Inc(PScan);
    PEnd := PScan;
    while (PEnd < Length(S)) and (S.Chars[PEnd] <> '.') and (S.Chars[PEnd] <> '#') do
      Inc(PEnd);
    Tok := S.Substring(PScan, PEnd - PScan);
    if Tok <> '' then
      if DelimCh = '.' then
      begin
        SetLength(SelClasses, Length(SelClasses) + 1);
        SelClasses[High(SelClasses)] := Tok;
      end
      else
        SelId := Tok;    // last #id wins (a compound with two ids can't match anyway)
    PScan := PEnd;
  end;

  // Match tag name
  if (SelTag <> '') and (SelTag <> '*') then
  begin
    if not SameText(SelTag, Tag.TagName) then Exit;
  end;

  // Match classes — every class in the compound must be on the element.
  if Length(SelClasses) > 0 then
  begin
    TagClass := Tag.GetAttribute('class', '').ToLower;
    Classes := TagClass.Split([' ']);
    for ci2 := 0 to High(SelClasses) do
    begin
      Found := False;
      for ClsPart in Classes do
        if SameText(ClsPart.Trim, SelClasses[ci2]) then
        begin
          Found := True;
          Break;
        end;
      if not Found then Exit;
    end;
  end;

  // Match ID
  if SelId <> '' then
  begin
    TagId := Tag.GetAttribute('id', '').ToLower;
    if not SameText(TagId, SelId) then Exit;
  end;

  // Must have matched at least something — the bare-pseudo or bare-attr
  // case (e.g. `:hover` or `[disabled]`) is allowed when one of the
  // pseudo-class flags is required or an attribute check is in play.
  if (SelTag = '') and (Length(SelClasses) = 0) and (SelId = '') and
     (not (RequireHover or RequireActive or RequireFocus or RequireChecked)) and
     (Length(AttrChecks) = 0) and (Length(StructChecks) = 0) and
     (Length(NotChecks) = 0) then Exit;

  // Pseudo-class state checks. All required flags must currently be set
  // on the tag for the selector to match.
  if RequireHover and (not Tag.IsHovered) then Exit;
  if RequireActive and (not Tag.IsActive) then Exit;
  if RequireFocus and (not Tag.IsFocused) then Exit;
  if RequireChecked and (not Tag.HasAttribute('checked')) then Exit;

  // Attribute checks — `[name]` requires presence, `[name="val"]` requires
  // exact value match.
  for Check in AttrChecks do
  begin
    if not Tag.HasAttribute(Check.Key) then Exit;
    if Check.Value <> #1#1 then
      if Tag.GetAttribute(Check.Key, '') <> Check.Value then Exit;
  end;

  // Structural pseudo-classes (evaluated last: they need the tag's position
  // among its element siblings, which the tag/class/id filters don't touch).
  for SPair in StructChecks do
    if not MatchesStructural(SPair.Key, SPair.Value, Tag) then Exit;

  // :not(...) — the tag must match none of the negated inner selectors.
  for NC in NotChecks do
    if MatchesSingleSelector(NC, Tag) then Exit;

  Result := True;
end;

function TCSSStyleSheet.CollectPseudoStyle(Tag: THTMLTag; const Which: string; Decls: TCSSDeclarations): Boolean;
var
  rule, temp: TCSSRule; sl, baseSel, k, v: string; suf2, suf1: string;
begin
  Result := False;
  suf2 := '::' + Which; suf1 := ':' + Which;
  for rule in FRules do
  begin
    sl := rule.SelectorLower;
    if not (sl.EndsWith(suf2) or sl.EndsWith(suf1)) then Continue;
    if sl.EndsWith(suf2) then baseSel := Copy(sl, 1, Length(sl) - Length(suf2))
    else baseSel := Copy(sl, 1, Length(sl) - Length(suf1));
    baseSel := Trim(baseSel);
    if baseSel = '' then baseSel := '*';
    if (rule.MediaCond <> '') and not MatchesMedia(rule.MediaCond) then Continue;
    temp := TCSSRule.Create;
    try
      temp.SelectorLower := baseSel;
      TokenizeSelector(baseSel, temp.SelectorParts, temp.SelectorCombs);
      if SelectorMatches(temp, Tag) then
      begin
        for k in rule.Declarations.Keys do
          if rule.Declarations.TryGetValue(k, v) then Decls.AddOrSetValue(k, v);  // later wins
        Result := True;
      end;
    finally
      temp.Free;
    end;
  end;
end;

function TCSSStyleSheet.SelectorMatches(Rule: TCSSRule; Tag: THTMLTag): Boolean;
// Uses Rule.SelectorParts / SelectorCombs cached at parse time. Matches the
// subject (last simple selector) against the tag, then walks leftward honouring
// each combinator: descendant (any ancestor, greedy), child (direct parent),
// adjacent-sibling (immediately preceding element), general-sibling (any
// preceding element). Greedy — sufficient for the selectors real pages use.
var
  Current, Cand: THTMLTag;
  k: Integer;
  comb: string;
  matched: Boolean;
begin
  Result := False;
  if not Assigned(Tag) or (Tag.TagName = '#text') or (Tag.TagName = 'root') then
    Exit;
  if Length(Rule.SelectorParts) = 0 then Exit;

  // Match the subject (last simple selector) against the tag
  if not MatchesSingleSelector(Rule.SelectorParts[High(Rule.SelectorParts)], Tag) then
    Exit;

  if Length(Rule.SelectorParts) = 1 then
    Exit(True);

  Current := Tag;
  for k := Length(Rule.SelectorParts) - 2 downto 0 do
  begin
    if k < Length(Rule.SelectorCombs) then comb := Rule.SelectorCombs[k] else comb := 'desc';
    if comb = 'child' then
    begin
      Current := Current.Parent;
      if not Assigned(Current) or not MatchesSingleSelector(Rule.SelectorParts[k], Current) then Exit;
    end
    else if comb = 'adj' then
    begin
      Cand := PrevElementSibling(Current);
      if not Assigned(Cand) or not MatchesSingleSelector(Rule.SelectorParts[k], Cand) then Exit;
      Current := Cand;
    end
    else if comb = 'sib' then
    begin
      Cand := PrevElementSibling(Current); matched := False;
      while Assigned(Cand) do
      begin
        if MatchesSingleSelector(Rule.SelectorParts[k], Cand) then begin matched := True; Break; end;
        Cand := PrevElementSibling(Cand);
      end;
      if not matched then Exit;
      Current := Cand;
    end
    else  // descendant: greedy walk up ancestors
    begin
      Current := Current.Parent; matched := False;
      while Assigned(Current) do
      begin
        if MatchesSingleSelector(Rule.SelectorParts[k], Current) then begin matched := True; Break; end;
        Current := Current.Parent;
      end;
      if not matched then Exit;
    end;
  end;
  Result := True;
end;

procedure TCSSStyleSheet.ApplyTo(Tag: THTMLTag; Declarations: TCSSDeclarations);
var
  MatchedRules: TList<TCSSRule>;
  LocalProps: TDictionary<string, string>;
  Candidates: TList<TCSSRule>;
  Seen: TDictionary<TCSSRule, Boolean>;
  PropPair: TPair<string, string>;
  TagId, TagClassAttr, ClsTrimmed, TagName, Val, Cls: string;
  ClsParts: TStringArray;
  List: TList<TCSSRule>;
  R, Rule: TCSSRule;
  J: Integer;
begin
  // Collect matching rules and sort by specificity (lower first, so higher overrides)
  MatchedRules := TList<TCSSRule>.Create;
  // Create a local copy of global custom props for this element's scope.
  // This prevents scoped vars from one element leaking into the next.
  LocalProps := TDictionary<string, string>.Create;
  try
    // Start with global custom props (from :root and *)
    for PropPair in FCustomProps do
      LocalProps.AddOrSetValue(PropPair.Key, PropPair.Value);
    // Overlay @media-conditional :root vars whose query currently holds
    // (e.g. prefers-color-scheme: dark theme swaps) — later matches win.
    for J := 0 to High(FMediaCustom) do
      if MatchesMedia(FMediaCustom[J].Cond) then
        LocalProps.AddOrSetValue(FMediaCustom[J].Name, FMediaCustom[J].Val);

    // Indexed cascade: instead of asking every rule "do you match?", we
    // build a candidate set from rules indexed by the tag's id, classes,
    // tag name, plus the universal-rule bucket. SelectorMatches then
    // verifies (descendants, pseudo-classes, attribute filters).
    Candidates := TList<TCSSRule>.Create;
    Seen := TDictionary<TCSSRule, Boolean>.Create;
    try
      TagId := Tag.GetAttribute('id', '').ToLower;
      if TagId <> '' then
      begin
        if FRulesByKey.TryGetValue('#' + TagId, List) then
          for R in List do
            if not Seen.ContainsKey(R) then begin Candidates.Add(R); Seen.Add(R, True); end;
      end;

      TagClassAttr := Tag.GetAttribute('class', '').ToLower;
      if TagClassAttr <> '' then
      begin
        ClsParts := TagClassAttr.Split([' ']);
        for Cls in ClsParts do
        begin
          ClsTrimmed := Cls.Trim;
          if ClsTrimmed = '' then Continue;
          if FRulesByKey.TryGetValue('.' + ClsTrimmed, List) then
            for R in List do
              if not Seen.ContainsKey(R) then begin Candidates.Add(R); Seen.Add(R, True); end;
        end;
      end;

      TagName := Tag.TagName.ToLower;
      if TagName <> '' then
      begin
        if FRulesByKey.TryGetValue(TagName, List) then
          for R in List do
            if not Seen.ContainsKey(R) then begin Candidates.Add(R); Seen.Add(R, True); end;
      end;

      // Universal rules (selectors with no clear routing key — e.g. `*`,
      // `[disabled]`, anything that fell through). Always considered.
      for R in FUniversalRules do
        if not Seen.ContainsKey(R) then begin Candidates.Add(R); Seen.Add(R, True); end;

      // Verify each candidate with the full selector matcher (handles
      // descendant ancestry, pseudo-classes, attribute filters), and drop any
      // whose @media condition doesn't currently hold.
      for Rule in Candidates do
        if SelectorMatches(Rule, Tag) and
           ((Rule.MediaCond = '') or MatchesMedia(Rule.MediaCond)) then
          MatchedRules.Add(Rule);
    finally
      Seen.Free;
      Candidates.Free;
    end;

    // Sort by specificity ascending (stable: use SourceOrder as tiebreaker).
    // Later rules with equal specificity override earlier ones, matching CSS cascade.
    MatchedRules.Sort(TComparer<TCSSRule>.Construct(CompareCSSRules));

    // Pass 1: Collect ALL scoped --custom-property declarations from matching rules.
    // This must happen before resolving var() so that e.g. .btn-danger's --bs-btn-bg
    // is available when .btn's background-color: var(--bs-btn-bg) is resolved.
    for Rule in MatchedRules do
      for PropPair in Rule.Declarations do
        if PropPair.Key.StartsWith('--') then
          LocalProps.AddOrSetValue(PropPair.Key, PropPair.Value);

    // Pass 2: Resolve var() references using local scope and add to output declarations
    for Rule in MatchedRules do
      for PropPair in Rule.Declarations do
        if not PropPair.Key.StartsWith('--') then
        begin
          Val := PropPair.Value;
          if Val.Contains('var(') then
            Val := ResolveVarWith(Val, LocalProps);
          Declarations.AddOrSetValue(PropPair.Key, Val);
        end;
  finally
    LocalProps.Free;
    MatchedRules.Free;
  end;
end;

// ═══════════════════════════════════════════════════════════════════════════
// THTMLParser
// ═══════════════════════════════════════════════════════════════════════════

constructor THTMLParser.Create;
begin
  inherited;
  FRoot := THTMLTag.Create;
  FRoot.TagName := 'root';
  FStyleBlocks := TStringList.Create;
  FLinkHrefs := TStringList.Create;
end;

destructor THTMLParser.Destroy;
begin
  FRoot.Free;
  FStyleBlocks.Free;
  FLinkHrefs.Free;
  inherited;
end;

function THTMLParser.Peek: Char;
begin
  if FPos <= FLen then
    Result := FHTML[FPos]
  else
    Result := #0;
end;

function THTMLParser.PeekAt(Offset: Integer): Char;
begin
  if (FPos + Offset >= 1) and (FPos + Offset <= FLen) then
    Result := FHTML[FPos + Offset]
  else
    Result := #0;
end;

procedure THTMLParser.Advance(Count: Integer);
begin
  Inc(FPos, Count);
end;

function THTMLParser.AtEnd: Boolean;
begin
  Result := FPos > FLen;
end;

procedure THTMLParser.SkipWhitespace;
begin
  while not AtEnd and CharInSet(Peek, [' ', #9, #10, #13]) do
    Advance;
end;

procedure THTMLParser.SkipComment;
begin
  // FPos points at '<', expect '<!-- ... -->'
  Advance(4); // skip '<!--'
  while not AtEnd do
  begin
    if (Peek = '-') and (PeekAt(1) = '-') and (PeekAt(2) = '>') then
    begin
      Advance(3);
      Exit;
    end;
    Advance;
  end;
end;

procedure THTMLParser.SkipDoctype;
begin
  // Skip everything until '>'
  while not AtEnd and (Peek <> '>') do
    Advance;
  if not AtEnd then
    Advance; // skip '>'
end;

procedure THTMLParser.SkipRawContent(const TagName: string);
var
  CloseTag: string;
  Match: Boolean;
  I: Integer;
  C: Char;
begin
  CloseTag := '</' + TagName;
  while not AtEnd do
  begin
    if (Peek = '<') and (PeekAt(1) = '/') then
    begin
      Match := True;
      for I := 0 to Length(CloseTag) - 1 do
      begin
        C := PeekAt(I);
        if LowerCase(C) <> LowerCase(CloseTag[I + 1]) then
        begin
          Match := False;
          Break;
        end;
      end;
      if Match then
      begin
        // Skip to end of closing tag
        Advance(Length(CloseTag));
        while not AtEnd and (Peek <> '>') do
          Advance;
        if not AtEnd then
          Advance; // skip '>'
        Exit;
      end;
    end;
    Advance;
  end;
end;

function THTMLParser.ReadRawContent(const TagName: string): string;
var
  CloseTag: string;
  StartPos, I: Integer;
  Match: Boolean;
  C: Char;
begin
  Result := '';
  CloseTag := '</' + TagName;
  StartPos := FPos;
  while not AtEnd do
  begin
    if (Peek = '<') and (PeekAt(1) = '/') then
    begin
      Match := True;
      for I := 0 to Length(CloseTag) - 1 do
      begin
        C := PeekAt(I);
        if LowerCase(C) <> LowerCase(CloseTag[I + 1]) then
        begin
          Match := False;
          Break;
        end;
      end;
      if Match then
      begin
        Result := Copy(FHTML, StartPos, FPos - StartPos);
        Advance(Length(CloseTag));
        while not AtEnd and (Peek <> '>') do
          Advance;
        if not AtEnd then
          Advance;
        Exit;
      end;
    end;
    Advance;
  end;
  Result := Copy(FHTML, StartPos, FPos - StartPos);
end;

function THTMLParser.ReadTagName: string;
begin
  Result := '';
  while not AtEnd and not CharInSet(Peek, [' ', '/', '>', #9, #10, #13]) do
  begin
    Result := Result + Peek;
    Advance;
  end;
  Result := Result.ToLower;
end;

function THTMLParser.ReadAttributeValue: string;
var
  Quote: Char;
begin
  Result := '';
  if AtEnd then Exit;

  if CharInSet(Peek, ['"', '''']) then
  begin
    Quote := Peek;
    Advance;
    while not AtEnd and (Peek <> Quote) do
    begin
      Result := Result + Peek;
      Advance;
    end;
    if not AtEnd then
      Advance; // skip closing quote
  end
  else
  begin
    while not AtEnd and not CharInSet(Peek, [' ', '>', '/', #9, #10, #13]) do
    begin
      Result := Result + Peek;
      Advance;
    end;
  end;
end;

procedure THTMLParser.ParseAttributes(Tag: THTMLTag);
var
  Key, Value: string;
begin
  while not AtEnd do
  begin
    SkipWhitespace;
    if AtEnd or (Peek = '>') or ((Peek = '/') and (PeekAt(1) = '>')) then
      Break;

    // Read attribute name
    Key := '';
    while not AtEnd and not CharInSet(Peek, [' ', '=', '>', '/', #9, #10, #13]) do
    begin
      Key := Key + Peek;
      Advance;
    end;
    Key := Key.ToLower.Trim;
    if Key = '' then
    begin
      Advance; // avoid infinite loop on unexpected chars
      Continue;
    end;

    SkipWhitespace;

    if not AtEnd and (Peek = '=') then
    begin
      Advance; // skip '='
      SkipWhitespace;
      Value := ReadAttributeValue;
    end
    else
      Value := Key; // standalone attribute like "checked"

    if Key = 'style' then
      ParseStyleAttribute(Value, Tag.Style)
    else
      Tag.Attributes.AddOrSetValue(Key, Value);
  end;
end;

procedure THTMLParser.ParseStyleAttribute(const StyleStr: string; Dict: TDictionary<string, string>);
var
  Pairs: TList<string>;
  Start, I, ParenDepth, ColonPos: Integer;
  PairStr, S: string;
begin
  // Split on ';' but skip semicolons inside url() parentheses
  Pairs := TList<string>.Create;
  try
    Start := 1;
    ParenDepth := 0;
    for I := 1 to Length(StyleStr) do
    begin
      if StyleStr[I] = '(' then
        Inc(ParenDepth)
      else if StyleStr[I] = ')' then
      begin
        if ParenDepth > 0 then
          Dec(ParenDepth);
      end
      else if (StyleStr[I] = ';') and (ParenDepth = 0) then
      begin
        Pairs.Add(Copy(StyleStr, Start, I - Start));
        Start := I + 1;
      end;
    end;
    if Start <= Length(StyleStr) then
      Pairs.Add(Copy(StyleStr, Start, Length(StyleStr) - Start + 1));

    for PairStr in Pairs do
    begin
      S := PairStr.Trim;
      if S = '' then Continue;
      // Split on first ':' only — can't use Split([':'], 2) because
      // Delphi's Split truncates at the Nth delimiter instead of keeping
      // the remainder (e.g. 'background-image: url(https://...)' would
      // lose everything after the ':' in 'https:').
      ColonPos := S.IndexOf(':');
      if ColonPos > 0 then
        Dict.AddOrSetValue(
          S.Substring(0, ColonPos).Trim.ToLower,
          S.Substring(ColonPos + 1).Trim);
    end;
  finally
    Pairs.Free;
  end;
end;

class function THTMLParser.DecodeEntities(const S: string): string;
var
  Builder: TStringBuilder;
  I, J, CodePoint: Integer;
  Entity: string;
begin
  Builder := TStringBuilder.Create(Length(S));
  try
    I := 1;
    while I <= Length(S) do
    begin
      if S[I] = '&' then
      begin
        J := I + 1;
        while (J <= Length(S)) and (S[J] <> ';') and (J - I < 12) do
          Inc(J);
        if (J <= Length(S)) and (S[J] = ';') then
        begin
          Entity := Copy(S, I + 1, J - I - 1).ToLower;
          if Entity = 'amp' then Builder.Append('&')
          else if Entity = 'lt' then Builder.Append('<')
          else if Entity = 'gt' then Builder.Append('>')
          else if Entity = 'nbsp' then Builder.Append(CodePointToUTF8(160))
          else if Entity = 'shy' then Builder.Append(CodePointToUTF8(173))   // soft hyphen U+00AD (hyphens)
          else if Entity = 'quot' then Builder.Append('"')
          else if Entity = 'apos' then Builder.Append('''')
          else if Entity = 'copy' then Builder.Append(CodePointToUTF8(169))
          else if Entity = 'reg' then Builder.Append(CodePointToUTF8(174))
          else if Entity = 'trade' then Builder.Append(CodePointToUTF8(8482))
          else if Entity = 'mdash' then Builder.Append(CodePointToUTF8(8212))
          else if Entity = 'ndash' then Builder.Append(CodePointToUTF8(8211))
          else if Entity = 'laquo' then Builder.Append(CodePointToUTF8(171))
          else if Entity = 'raquo' then Builder.Append(CodePointToUTF8(187))
          else if Entity = 'bull' then Builder.Append(CodePointToUTF8(8226))
          else if Entity = 'hellip' then Builder.Append(CodePointToUTF8(8230))
          else if Entity = 'minus' then Builder.Append(CodePointToUTF8(8722))
          else if Entity = 'times' then Builder.Append(CodePointToUTF8(215))
          else if Entity = 'divide' then Builder.Append(CodePointToUTF8(247))
          else if Entity = 'plusmn' then Builder.Append(CodePointToUTF8(177))
          else if Entity = 'deg' then Builder.Append(CodePointToUTF8(176))
          else if Entity = 'middot' then Builder.Append(CodePointToUTF8(183))
          else if Entity = 'check' then Builder.Append(CodePointToUTF8(10003))
          else if Entity = 'larr' then Builder.Append(CodePointToUTF8(8592))
          else if Entity = 'uarr' then Builder.Append(CodePointToUTF8(8593))
          else if Entity = 'rarr' then Builder.Append(CodePointToUTF8(8594))
          else if Entity = 'darr' then Builder.Append(CodePointToUTF8(8595))
          else if Entity = 'harr' then Builder.Append(CodePointToUTF8(8596))
          else if Entity.StartsWith('#x') then
          begin
            if TryStrToInt('$' + Entity.Substring(2), CodePoint) and (CodePoint > 0) then
              Builder.Append(CodePointToUTF8(CodePoint))
            else
              Builder.Append(Copy(S, I, J - I + 1));
          end
          else if Entity.StartsWith('#') then
          begin
            if TryStrToInt(Entity.Substring(1), CodePoint) and (CodePoint > 0) then
              Builder.Append(CodePointToUTF8(CodePoint))
            else
              Builder.Append(Copy(S, I, J - I + 1));
          end
          else
            Builder.Append(Copy(S, I, J - I + 1));
          I := J + 1;
          Continue;
        end;
      end;
      Builder.Append(S[I]);
      Inc(I);
    end;
    Result := Builder.ToString;
  finally
    Builder.Free;
  end;
end;

class function THTMLParser.IsVoidTag(const Name: string): Boolean;
begin
  Result := SameText(Name, 'br') or SameText(Name, 'hr') or
    SameText(Name, 'img') or SameText(Name, 'input') or
    SameText(Name, 'meta') or SameText(Name, 'link') or
    SameText(Name, 'col') or SameText(Name, 'area') or
    SameText(Name, 'base') or SameText(Name, 'embed') or
    SameText(Name, 'source') or SameText(Name, 'track') or
    SameText(Name, 'wbr') or SameText(Name, 'include');
end;

class function THTMLParser.IsBlockTag(const Name: string): Boolean;
begin
  Result := SameText(Name, 'html') or SameText(Name, 'body') or
    SameText(Name, 'div') or SameText(Name, 'p') or
    SameText(Name, 'h1') or SameText(Name, 'h2') or SameText(Name, 'h3') or
    SameText(Name, 'h4') or SameText(Name, 'h5') or SameText(Name, 'h6') or
    SameText(Name, 'blockquote') or SameText(Name, 'pre') or
    SameText(Name, 'hr') or SameText(Name, 'ul') or SameText(Name, 'ol') or
    SameText(Name, 'li') or SameText(Name, 'table') or
    SameText(Name, 'thead') or SameText(Name, 'tbody') or SameText(Name, 'tfoot') or
    SameText(Name, 'tr') or SameText(Name, 'form') or
    SameText(Name, 'section') or SameText(Name, 'article') or
    SameText(Name, 'nav') or SameText(Name, 'header') or
    SameText(Name, 'footer') or SameText(Name, 'main') or
    SameText(Name, 'aside') or SameText(Name, 'figure') or
    SameText(Name, 'figcaption') or SameText(Name, 'dl') or
    SameText(Name, 'dt') or SameText(Name, 'dd') or
    SameText(Name, 'details') or SameText(Name, 'summary') or
    SameText(Name, 'address') or SameText(Name, 'fieldset') or
    SameText(Name, 'search') or
    SameText(Name, 'menu') or SameText(Name, 'hgroup') or
    SameText(Name, 'dialog') or SameText(Name, 'caption');
end;

class function THTMLParser.IsIgnoredTag(const Name: string): Boolean;
begin
  Result := SameText(Name, 'head') or SameText(Name, 'meta') or
    SameText(Name, 'title');
end;

procedure THTMLParser.ParseChildren(Parent: THTMLTag; const StopTag: string);
var
  TextBuf: TStringBuilder;
  TagName: string;
  ChildTag: THTMLTag;
  SelfClose: Boolean;
  OldInPre: Boolean;
  InlineWS: string;
  RawText, DecodedText, Collapsed: string;
  LastWasSpace: Boolean;
  C: Char;
  TextNode: THTMLTag;
  CSSContent, Rel, Href: string;
begin
  TextBuf := TStringBuilder.Create;
  try
    while not AtEnd do
    begin
      // Check for tags
      if Peek = '<' then
      begin
        // Flush accumulated text
        if TextBuf.Length > 0 then
        begin
          RawText := TextBuf.ToString;
          TextBuf.Clear;
          DecodedText := DecodeEntities(RawText);
          // Collapse whitespace unless in <pre>
          if not FInPre then
          begin
            Collapsed := '';
            LastWasSpace := False;
            for C in DecodedText do
            begin
              if CharInSet(C, [' ', #9, #10, #13]) then
              begin
                if not LastWasSpace then
                  Collapsed := Collapsed + ' ';
                LastWasSpace := True;
              end
              else
              begin
                Collapsed := Collapsed + C;
                LastWasSpace := False;
              end;
            end;
            DecodedText := Collapsed;
          end;
          if DecodedText <> '' then
          begin
            TextNode := THTMLTag.Create;
            TextNode.TagName := '#text';
            TextNode.Text := DecodedText;
            TextNode.Parent := Parent;
            Parent.Children.Add(TextNode);
          end;
        end;

        // Comment?
        if (PeekAt(1) = '!') and (PeekAt(2) = '-') and (PeekAt(3) = '-') then
        begin
          SkipComment;
          Continue;
        end;

        // DOCTYPE?
        if (PeekAt(1) = '!') then
        begin
          SkipDoctype;
          Continue;
        end;

        // Closing tag?
        if PeekAt(1) = '/' then
        begin
          Advance(2); // skip '</'
          TagName := ReadTagName;
          // Skip to '>'
          while not AtEnd and (Peek <> '>') do
            Advance;
          if not AtEnd then
            Advance; // skip '>'
          if (StopTag <> '') and SameText(TagName, StopTag) then
            Exit;
          // Mismatched close tag — skip
          Continue;
        end;

        // Opening tag
        Advance; // skip '<'
        TagName := ReadTagName;
        if TagName = '' then
          Continue;

        // Parse attributes
        ChildTag := THTMLTag.Create;
        ChildTag.TagName := TagName;
        ChildTag.Parent := Parent;
        ParseAttributes(ChildTag);

        // Check for self-closing '/>'
        SelfClose := False;
        if not AtEnd and (Peek = '/') then
        begin
          Advance;
          SelfClose := True;
        end;
        if not AtEnd and (Peek = '>') then
          Advance; // skip '>'

        // <style> — capture CSS content
        if SameText(TagName, 'style') and not SelfClose then
        begin
          CSSContent := ReadRawContent(TagName);
          FStyleBlocks.Add(CSSContent);
          ChildTag.Free;
          Continue;
        end;

        // <script> — skip content
        if SameText(TagName, 'script') and not SelfClose then
        begin
          SkipRawContent(TagName);
          ChildTag.Free;
          Continue;
        end;

        // <link rel="stylesheet" href="..."> — capture href
        if SameText(TagName, 'link') then
        begin
          Rel := ChildTag.GetAttribute('rel', '').ToLower;
          Href := ChildTag.GetAttribute('href', '');
          if (Rel = 'stylesheet') and (Href <> '') then
            FLinkHrefs.Add(Href);
          ChildTag.Free;
          Continue;
        end;

        // Other ignored tags (head, meta, title)
        if IsIgnoredTag(TagName) then
        begin
          ChildTag.Free;
          Continue;
        end;

        Parent.Children.Add(ChildTag);

        // <iframe> content is raw text (fallback for UAs without frames, as in
        // the HTML spec) — never parsed or laid out; the shell hosts the page
        if SameText(TagName, 'iframe') and not SelfClose then
        begin
          SkipRawContent(TagName);
          Continue;
        end;

        // Void or self-closing — no children
        if IsVoidTag(TagName) or SelfClose then
          Continue;

        // <codearea> — a code editor control: its body is LITERAL source (which may
        // contain '<', e.g. PHP's <?php), so read it raw like <script>, keep it as a
        // single #text child, and seed the control's `value`. The lang attr picks the
        // highlighter; rendering/editing is handled as a textarea in the layout.
        if SameText(TagName, 'codearea') then
        begin
          RawText := ReadRawContent(TagName);
          RawText := DecodeEntities(RawText);
          if (Length(RawText) > 0) and (RawText[1] = #10) then Delete(RawText, 1, 1); // drop one leading newline after the tag
          TextNode := THTMLTag.Create;
          TextNode.TagName := '#text';
          TextNode.Text := RawText;
          TextNode.Parent := ChildTag;
          ChildTag.Children.Add(TextNode);
          if not ChildTag.HasAttribute('value') then
            ChildTag.Attributes.AddOrSetValue('value', RawText);
          Continue;
        end;

        // Recurse children. Preserve raw whitespace inside <pre>, and inside any
        // element whose inline style asks for a preformatted white-space mode
        // (so `<div style="white-space:pre-wrap">` keeps its newlines — the DOM
        // stays collapsed everywhere else, which the layout re-processes).
        OldInPre := FInPre;
        if SameText(TagName, 'pre') or SameText(TagName, 'textarea') or
           (ChildTag.Style.TryGetValue('white-space', InlineWS) and
            LowerCase(Trim(InlineWS)).StartsWith('pre')) then
          FInPre := True;
        ParseChildren(ChildTag, TagName);
        FInPre := OldInPre;
      end
      else
      begin
        TextBuf.Append(Peek);
        Advance;
      end;
    end;

    // Flush remaining text
    if TextBuf.Length > 0 then
    begin
      RawText := TextBuf.ToString;
      DecodedText := DecodeEntities(RawText);
      if not FInPre then
      begin
        Collapsed := '';
        LastWasSpace := False;
        for C in DecodedText do
        begin
          if CharInSet(C, [' ', #9, #10, #13]) then
          begin
            if not LastWasSpace then
              Collapsed := Collapsed + ' ';
            LastWasSpace := True;
          end
          else
          begin
            Collapsed := Collapsed + C;
            LastWasSpace := False;
          end;
        end;
        DecodedText := Collapsed;
      end;
      if DecodedText <> '' then
      begin
        TextNode := THTMLTag.Create;
        TextNode.TagName := '#text';
        TextNode.Text := DecodedText;
        TextNode.Parent := Parent;
        Parent.Children.Add(TextNode);
      end;
    end;
  finally
    TextBuf.Free;
  end;
end;

procedure THTMLParser.Parse(const HTML: string);
var
  I: Integer;
begin
  // Clear old tree. Null each child's Parent before freeing so its now self-
  // detaching destructor doesn't mutate FRoot.Children mid-iteration; the
  // explicit Clear then drops the (freed) references. Index walk, not for-in.
  for I := FRoot.Children.Count - 1 downto 0 do
  begin
    FRoot.Children[I].Parent := nil;
    FRoot.Children[I].Free;
  end;
  FRoot.Children.Clear;
  FStyleBlocks.Clear;
  FLinkHrefs.Clear;

  FHTML := HTML;
  FLen := Length(FHTML);
  FPos := 1;
  FInPre := False;

  if FLen = 0 then Exit;

  ParseChildren(FRoot);
end;

// ═══════════════════════════════════════════════════════════════════════════
// TEdgeValues
// ═══════════════════════════════════════════════════════════════════════════

procedure TEdgeValues.Clear;
begin
  Top := 0; Right := 0; Bottom := 0; Left := 0;
end;

procedure TEdgeValues.SetAll(V: Single);
begin
  Top := V; Right := V; Bottom := V; Left := V;
end;

function TEdgeValues.Horz: Single;
begin
  Result := Left + Right;
end;

function TEdgeValues.Vert: Single;
begin
  Result := Top + Bottom;
end;

function TEdgeValues.Any: Boolean;
begin
  Result := (Top > 0) or (Right > 0) or (Bottom > 0) or (Left > 0);
end;

// ═══════════════════════════════════════════════════════════════════════════
// TComputedStyle
// ═══════════════════════════════════════════════════════════════════════════

procedure TComputedStyle.SetBorderWidth(W: Single);
begin
  BorderWidths.SetAll(W);
end;

procedure TComputedStyle.SetBorderColor(C: TAlphaColor);
begin
  BorderColors[0] := C;
  BorderColors[1] := C;
  BorderColors[2] := C;
  BorderColors[3] := C;
end;

function TComputedStyle.BorderColor: TAlphaColor;
begin
  Result := BorderColors[0];  // return top color as default
end;

function TComputedStyle.CornerRadius(Index: Integer): Single;
begin
  if (Index < 0) or (Index > 3) then Exit(0);
  if BorderRadii[Index] >= 0 then
    Result := BorderRadii[Index]
  else if BorderRadius > 0 then
    Result := BorderRadius
  else
    Result := 0;
end;

function TComputedStyle.HasUniformRadius: Boolean;
var
  R0: Single;
begin
  R0 := CornerRadius(0);
  Result := SameValue(R0, CornerRadius(1)) and
            SameValue(R0, CornerRadius(2)) and
            SameValue(R0, CornerRadius(3));
end;

function TComputedStyle.MaxCornerRadius: Single;
var
  I: Integer;
  V: Single;
begin
  Result := 0;
  for I := 0 to 3 do
  begin
    V := CornerRadius(I);
    if V > Result then Result := V;
  end;
end;

class function TComputedStyle.Default: TComputedStyle;
begin
  // FPC port note: the Delphi original left a handful of numeric fields
  // uninitialised (function-result garbage): BoxShadow offsets/colour,
  // text-shadow offsets/colour, gradient colours/angle, transform
  // translate/rotate. Zero them explicitly for determinism.
  Result.BoxShadow.OffsetX := 0;
  Result.BoxShadow.OffsetY := 0;
  Result.BoxShadow.BlurRadius := 0;
  Result.BoxShadow.SpreadRadius := 0;
  Result.BoxShadow.Color := 0;
  Result.BoxShadow.Inset := False;
  Result.TextShadowOffsetX := 0;
  Result.TextShadowOffsetY := 0;
  Result.TextShadowBlur := 0;
  Result.TextShadowColor := 0;
  Result.BgGradientStart := 0;
  Result.BgGradientEnd := 0;
  Result.BgGradientAngle := 0;
  Result.TransformTranslateX := 0;
  Result.TransformTranslateY := 0;
  Result.TransformTranslateXPct := 0;
  Result.TransformTranslateYPct := 0;
  Result.TransformRotate := 0;
  Result.AnimName := ''; Result.AnimDuration := 0; Result.AnimDelay := 0; Result.AnimIterCount := 1; Result.AnimTiming := 'ease'; Result.AnimDirection := 'normal'; Result.TransitionDuration := 0; Result.TransitionDelay := 0; Result.TransitionTiming := 'ease'; Result.TransitionProp := 'all';

  Result.FontFamily := 'Segoe UI';
  Result.FontSize := 14;
  Result.Bold := False;
  Result.FontWeight := 400;
  Result.Italic := False;
  Result.Color := TAlphaColors.Black;
  Result.BackgroundColor := TAlphaColors.Null;
  Result.TextDecoration := 'none';
  Result.TextDecorationStyle := 'solid';
  Result.TextDecorationColor := 0;
  Result.UnderThickness := 0; Result.UnderOffset := 0;
  Result.TextEmphasisStyle := ''; Result.TextEmphasisColor := 0; Result.TextEmphasisOver := True;
  Result.TextAlign := TTextAlign.Leading;
  Result.TextJustify := False;
  Result.TextAlignSet := False;
  Result.TextAlignLast := '';
  Result.TabSize := 8;
  Result.Direction := 'ltr';
  Result.BidiForce := ''; Result.BidiOverride := False;
  Result.LineHeight := 1.4;
  Result.VerticalAlign := 'baseline';
  Result.CaptionSide := 'top';
  Result.TableLayout := ''; Result.EmptyCells := 'show';
  Result.Margin.Clear;
  Result.Padding.Clear;
  Result.SetBorderColor(TAlphaColors.Black);
  Result.BorderWidths.Clear;
  Result.BorderStyle := 'solid';
  Result.BorderRadius := -1;
  Result.BorderRadii[0] := -1;
  Result.BorderRadii[1] := -1;
  Result.BorderRadii[2] := -1;
  Result.BorderRadii[3] := -1;
  Result.BorderRadiiPct[0] := False;
  Result.BorderRadiiPct[1] := False;
  Result.BorderRadiiPct[2] := False;
  Result.BorderRadiiPct[3] := False;
  Result.ExplicitWidth := -1;
  Result.ExplicitHeight := -1;
  Result.AspectRatio := 0;
  Result.Display := 'block';
  Result.WhiteSpace := 'normal';
  Result.TextWrap := '';
  Result.BoxSizing := 'content-box';
  Result.CSSCursor := '';
  Result.TextTransform := 'none';
  Result.SmallCaps := False;
  Result.FontStretch := 1.0;
  Result.Opacity := 1.0;
  Result.MinWidth := -1;
  Result.MaxWidth := -1;
  Result.MinHeight := -1;
  Result.MaxHeight := -1;
  Result.LetterSpacing := 0;
  Result.WordSpacing := 0;
  Result.ListStyleInside := False;
  Result.TextIndent := 0;
  Result.Quotes := '';
  Result.Visibility := 'visible';
  Result.ListStyleType := '';
  Result.ListStyleImage := '';
  Result.Overflow := 'visible';
  Result.Resize := 'none'; Result.UserSelect := 'auto';
  Result.OverflowX := 'visible';
  Result.OverflowY := 'visible';
  Result.WordBreak := 'normal';
  Result.OverflowWrap := 'normal';
  Result.Hyphens := 'manual';
  Result.TextOverflow := 'clip'; Result.LineClamp := 0;
  Result.BoxShadow.Active := False;
  Result.BoxShadowCount := 0;
  Result.ObjectFit := 'fill';
  Result.ObjectPosition := '';
  Result.BackgroundImage := '';
  Result.BackgroundSize := 'auto';
  Result.CSSPosition := 'static';
  Result.ZIndex := 0;
  Result.CSSTop := -9999;
  Result.CSSLeft := -9999;
  Result.CSSRight := -9999;
  Result.CSSBottom := -9999;
  Result.OutlineWidth := 0;
  Result.OutlineColor := TAlphaColors.Null;
  Result.OutlineStyle := 'none';
  Result.OutlineOffset := 0;
  Result.CSSFloat := 'none';
  Result.FlexDirection := 'row';
  Result.FlexWrap := 'nowrap';
  Result.JustifyContent := 'flex-start';
  Result.AlignItems := 'stretch';
  Result.AlignContent := 'stretch';
  Result.FlexGrow := 0;
  Result.FlexShrink := 1;
  Result.FlexBasis := -1;
  Result.FlexGap := 0;
  Result.AlignSelf := ''; Result.JustifyItems := ''; Result.JustifySelf := ''; Result.CSSOrder := 0;
  Result.GridTemplateColumns := ''; Result.GridTemplateRows := ''; Result.GridAutoRows := '';
  Result.GridColumn := ''; Result.GridRow := ''; Result.GridTemplateAreas := ''; Result.GridArea := '';
  Result.RowGap := 0; Result.ColGap := 0;
  Result.ColumnCount := 0; Result.ColumnWidth := -1;
  Result.ColumnRuleWidth := 0; Result.ColumnRuleColor := TAlphaColors.Null; Result.ColumnRuleStyle := 'none';
  Result.ColumnSpan := '';
  Result.TextShadowActive := False;
  Result.BgPosX := 0;
  Result.BgPosY := 0;
  Result.BgRepeat := 'no-repeat';
  Result.BgGradientActive := False;
  Result.BgGradientRadial := False;
  Result.BgGradientConic := False;
  Result.BgGradientRepeating := False;
  Result.BgGradientPeriodPx := 0;
  Result.GradStopCount := 0;
  Result.BackgroundClipText := False;
  Result.AppearanceNone := False;
  Result.AccentColor := 0; Result.CaretColor := 0; Result.BackgroundExplicit := False; Result.PointerEventsNone := False; Result.BorderCollapse := False; Result.BorderSpacing := 0;
  Result.TransformActive := False;
  Result.TransformScaleX := 1;
  Result.TransformSkewX := 0; Result.TransformSkewY := 0; Result.TransformOriginX := -50; Result.TransformOriginY := -50;
  Result.TransformMatrixSet := False;
  Result.Transform3DSet := False;
  Result.Perspective := 0; Result.PerspectiveOriginX := -50; Result.PerspectiveOriginY := -50;
  Result.Preserve3D := False; Result.BackfaceHidden := False;
  Result.ClipPath := '';
  Result.Filter := ''; Result.BackdropFilter := ''; Result.MaskImage := ''; Result.MixBlendMode := ''; Result.BackgroundBlendMode := '';
  Result.TransformScaleY := 1;
  Result.CSSClear := 'none';
end;

class function TComputedStyle.ParseColor(const S: string): TAlphaColor;
var
  Str, Inner: string;
  R, G, B, A: Byte;
  Parts: TStringArray;
begin
  Result := TAlphaColors.Black;
  Str := S.Trim.ToLower;
  if Str = '' then Exit;

  // Named colors
  if Str = 'red' then Exit(TAlphaColors.Red);
  if Str = 'blue' then Exit(TAlphaColors.Blue);
  if Str = 'green' then Exit(TAlphaColors.Green);
  if Str = 'black' then Exit(TAlphaColors.Black);
  if Str = 'white' then Exit(TAlphaColors.White);
  if Str = 'gray' then Exit(TAlphaColors.Gray);
  if Str = 'grey' then Exit(TAlphaColors.Gray);
  if Str = 'silver' then Exit(TAlphaColors.Silver);
  if Str = 'maroon' then Exit($FF800000);
  if Str = 'navy' then Exit($FF000080);
  if Str = 'olive' then Exit($FF808000);
  if Str = 'teal' then Exit($FF008080);
  if Str = 'purple' then Exit($FF800080);
  if Str = 'fuchsia' then Exit(TAlphaColors.Fuchsia);
  if Str = 'aqua' then Exit(TAlphaColors.Aqua);
  if Str = 'lime' then Exit(TAlphaColors.Lime);
  if Str = 'orange' then Exit(TAlphaColors.Orange);
  if Str = 'yellow' then Exit(TAlphaColors.Yellow);
  if Str = 'pink' then Exit($FFFFC0CB);
  if Str = 'brown' then Exit($FFA52A2A);
  if Str = 'cyan' then Exit(TAlphaColors.Cyan);
  if Str = 'magenta' then Exit(TAlphaColors.Magenta);
  if Str = 'lightgray' then Exit(TAlphaColors.Lightgray);
  if Str = 'lightgrey' then Exit(TAlphaColors.Lightgray);
  if Str = 'darkgray' then Exit(TAlphaColors.Darkgray);
  if Str = 'darkgrey' then Exit(TAlphaColors.Darkgray);
  if Str = 'transparent' then Exit(TAlphaColors.Null);

  // #RGB or #RRGGBB
  if Str.StartsWith('#') then
  begin
    Str := Str.Substring(1);
    if Length(Str) = 3 then
      Str := Str[1] + Str[1] + Str[2] + Str[2] + Str[3] + Str[3];
    if Length(Str) = 6 then
    begin
      try
        R := StrToInt('$' + Str.Substring(0, 2));
        G := StrToInt('$' + Str.Substring(2, 2));
        B := StrToInt('$' + Str.Substring(4, 2));
        Result := (TAlphaColor(255) shl 24) or (TAlphaColor(R) shl 16) or
                  (TAlphaColor(G) shl 8) or TAlphaColor(B);
      except
      end;
    end;
    Exit;
  end;

  // rgb(r, g, b) or rgba(r, g, b, a)
  if Str.StartsWith('rgb') then
  begin
    Inner := Str;
    Inner := Inner.Replace('rgba(', '').Replace('rgb(', '').Replace(')', '');
    Parts := Inner.Split([',']);
    if Length(Parts) >= 3 then
    begin
      try
        R := StrToInt(Parts[0].Trim);
        G := StrToInt(Parts[1].Trim);
        B := StrToInt(Parts[2].Trim);
        if Length(Parts) >= 4 then
          A := Round(StrToFloat(Parts[3].Trim) * 255)
        else
          A := 255;
        Result := (TAlphaColor(A) shl 24) or (TAlphaColor(R) shl 16) or
                  (TAlphaColor(G) shl 8) or TAlphaColor(B);
      except
      end;
    end;
  end;
end;

{ ---- calc() / min() / max() / clamp() length evaluator ------------------- }

var
  GCalcVpW: Single = 0;     // viewport width  (px) for vw/vmin/vmax in calc
  GCalcVpH: Single = 0;     // viewport height (px) for vh/vmin/vmax in calc
  GSafeTop: Single = 0;
  GSafeRight: Single = 0;
  GSafeBottom: Single = 0;
  GSafeLeft: Single = 0;
  GCalcExprs: array of string;   // deferred %-bearing exprs, keyed by the marker
                                 // returned from ParseLength ("<emSize>|<expr>")

const
  CALC_DEFER = -100000;     // ParseLength returns CALC_DEFER-idx for a deferred expr

{ Reset the deferred-calc side table and set the viewport for vw/vh resolution
  (called by the layout engine before each build). }
procedure SetCalcContext(VpW, VpH: Single);
begin
  GCalcVpW := VpW; GCalcVpH := VpH;
  SetLength(GCalcExprs, 0);
end;

procedure SetSafeAreaInsets(Top, Right, Bottom, Left: Single);
begin
  GSafeTop := Top; GSafeRight := Right; GSafeBottom := Bottom; GSafeLeft := Left;
end;

{ Evaluate a calc/min/max/clamp expression to px. `+ - * /` with the usual
  precedence, parens, px/em/rem/pt/vw/vh/vmin/vmax and % (% against PctBase; when
  PctBase < 0 the % is unknown → contributes 0 and HadPct is set). NestFns lets
  min()/max()/clamp() appear anywhere. }
function EvalCalc(const Expr: string; EmSize, PctBase: Single; out HadPct: Boolean): Single;
var P: Integer; S: string;

  procedure Skip; begin while (P <= Length(S)) and (S[P] = ' ') do Inc(P); end;
  function ParseE: Single; forward;

  function UnitVal(const Num: string; const U: string): Single;
  var n: Single;
  begin
    n := StrToFloatDef(Num, 0);
    if U = 'px' then Result := n
    else if U = 'rem' then Result := n * 16
    else if U = 'em' then Result := n * EmSize
    else if U = 'pt' then Result := n * 1.333
    else if U = 'vw' then Result := n * GCalcVpW / 100
    else if U = 'vh' then Result := n * GCalcVpH / 100
    else if U = 'vmin' then Result := n * Min(GCalcVpW, GCalcVpH) / 100
    else if U = 'vmax' then Result := n * Max(GCalcVpW, GCalcVpH) / 100
    else if U = '%' then
    begin
      HadPct := True;
      if PctBase >= 0 then Result := n * PctBase / 100 else Result := 0;
    end
    else Result := n;   // unitless
  end;

  function ParseFactor: Single;
  var st, num, u, envStart: Integer; fn, envName: string; args: array of Single; na: Integer;
  begin
    Skip;
    Result := 0;
    if P > Length(S) then Exit;
    if S[P] = '(' then
    begin Inc(P); Result := ParseE; Skip; if (P <= Length(S)) and (S[P] = ')') then Inc(P); Exit; end;
    if S[P] = '-' then begin Inc(P); Exit(-ParseFactor); end;
    if S[P] = '+' then begin Inc(P); Exit(ParseFactor); end;
    // function: min / max / clamp
    if (S[P] in ['a'..'z']) then
    begin
      st := P;
      while (P <= Length(S)) and (S[P] in ['a'..'z']) do Inc(P);
      fn := Copy(S, st, P - st);
      Skip;
      if (P <= Length(S)) and (S[P] = '(') then
      begin
        Inc(P); na := 0; envName := '';
        if fn = 'env' then
        begin
          Skip; envStart := P;
          while (P <= Length(S)) and (S[P] in ['a'..'z', '0'..'9', '-', '_']) do Inc(P);
          envName := Copy(S, envStart, P - envStart);
          if (P <= Length(S)) and (S[P] = ',') then Inc(P);
        end;
        repeat
          SetLength(args, na + 1); args[na] := ParseE; Inc(na); Skip;
          if (P <= Length(S)) and (S[P] = ',') then begin Inc(P); Continue; end;
          Break;
        until False;
        if (P <= Length(S)) and (S[P] = ')') then Inc(P);
        if (fn = 'min') and (na > 0) then
        begin Result := args[0]; for u := 1 to na - 1 do Result := Min(Result, args[u]); end
        else if (fn = 'max') and (na > 0) then
        begin Result := args[0]; for u := 1 to na - 1 do Result := Max(Result, args[u]); end
        else if (fn = 'clamp') and (na >= 3) then
          Result := Min(Max(args[0], args[1]), args[2])
        else if fn = 'env' then
        begin
          if envName = 'safe-area-inset-top' then Result := GSafeTop
          else if envName = 'safe-area-inset-right' then Result := GSafeRight
          else if envName = 'safe-area-inset-bottom' then Result := GSafeBottom
          else if envName = 'safe-area-inset-left' then Result := GSafeLeft
          else if na >= 1 then Result := args[0]
          else Result := 0;
        end
        else if na > 0 then Result := args[0];
        Exit;
      end;
      Exit(0);   // bare identifier we don't know
    end;
    // number with optional unit
    st := P;
    while (P <= Length(S)) and (S[P] in ['0'..'9', '.']) do Inc(P);
    num := st;
    u := P;
    while (P <= Length(S)) and (S[P] in ['a'..'z', '%']) do Inc(P);
    Result := UnitVal(Copy(S, num, u - num), Copy(S, u, P - u));
  end;

  function ParseT: Single;
  var op: Char; rhs: Single;
  begin
    Result := ParseFactor; Skip;
    while (P <= Length(S)) and (S[P] in ['*', '/']) do
    begin
      op := S[P]; Inc(P); rhs := ParseFactor;
      if op = '*' then Result := Result * rhs
      else if rhs <> 0 then Result := Result / rhs else Result := 0;
      Skip;
    end;
  end;

  function ParseE: Single;
  var op: Char;
  begin
    Result := ParseT; Skip;
    while (P <= Length(S)) and (S[P] in ['+', '-']) do
    begin
      op := S[P]; Inc(P);
      if op = '+' then Result := Result + ParseT else Result := Result - ParseT;
      Skip;
    end;
  end;

begin
  HadPct := False;
  S := Expr; P := 1;
  Result := ParseE;
end;

{ Resolve a ParseLength result that was deferred (a %-bearing calc) now that the
  percentage base is known. Returns V unchanged when it is not a deferred marker. }
function ResolveCalc(V, PctBase: Single): Single;
var idx, bar: Integer; rec, emS, expr: string; dummy: Boolean;
begin
  Result := V;
  if V > CALC_DEFER + 1 then Exit;     // not a deferred marker
  idx := Round(CALC_DEFER - V);
  if (idx < 0) or (idx > High(GCalcExprs)) then Exit(0);
  rec := GCalcExprs[idx];
  bar := Pos('|', rec);
  emS := Copy(rec, 1, bar - 1); expr := Copy(rec, bar + 1, MaxInt);
  Result := EvalCalc(expr, StrToFloatDef(emS, 16), PctBase, dummy);
end;

class function TComputedStyle.ParseLength(const S: string; EmSize: Single): Single;
var
  Str: string;
  CalcInner: string;
  Terms: TStringArray;
  Term: string;
  I: Integer;
  HadPctDummy: Boolean;
begin
  Str := S.Trim.ToLower;
  if Str = '' then Exit(0);
  if Str = 'auto' then Exit(-1);
  // Shrink-to-fit width keywords collapse onto one sentinel, outside every
  // percentage marker (it used to be -3, which swallowed width:3%).
  if (Str = 'fit-content') or (Str = 'min-content') or (Str = 'max-content') then
    Exit(LEN_FIT_CONTENT);

  // calc() / min() / max() / clamp(): full expression eval (+ - * /, px/em/rem/
  // pt/vw/vh/vmin/vmax). A % term needs the container size, so those are deferred
  // (a marker resolved by ResolveCalc at layout time); %-free exprs resolve now.
  if Str.StartsWith('calc(') or Str.StartsWith('min(') or
     Str.StartsWith('max(') or Str.StartsWith('clamp(') or Str.StartsWith('env(') then
  begin
    if Str.StartsWith('calc(') and Str.EndsWith(')') then
      CalcInner := Copy(Str, 6, Length(Str) - 6).Trim
    else
      CalcInner := Str;   // min()/max()/clamp()/env() are themselves the expression
    if Pos('%', CalcInner) > 0 then
    begin
      I := Length(GCalcExprs); SetLength(GCalcExprs, I + 1);
      GCalcExprs[I] := FloatToStr(EmSize) + '|' + CalcInner;
      Exit(CALC_DEFER - I);
    end;
    Result := EvalCalc(CalcInner, EmSize, -1, HadPctDummy);
    if Result < 0 then Result := 0;   // a negative size collides with %-markers; clamp
    Exit;
  end;

  if Str.EndsWith('rem') then
  begin
    // rem = root em; approximate as 16px base (since we don't track root font size)
    Result := StrToFloatDef(Str.Replace('rem', ''), 0) * 16;
  end
  else if Str.EndsWith('em') then
  begin
    Result := StrToFloatDef(Str.Replace('em', ''), 0) * EmSize;
  end
  // ch (advance of '0') and ex (x-height) ≈ half an em — we don't measure the
  // font here, so use the standard 0.5em approximation (prevents e.g. a
  // `max-width:65ch` from mis-parsing to 0 and collapsing the element).
  else if Str.EndsWith('ch') then
    Result := StrToFloatDef(Str.Replace('ch', ''), 0) * EmSize * 0.5
  else if Str.EndsWith('ex') then
    Result := StrToFloatDef(Str.Replace('ex', ''), 0) * EmSize * 0.5
  // viewport units — resolve against the ICB set by SetCalcContext (0 before then)
  else if Str.EndsWith('vmin') then
    Result := StrToFloatDef(Str.Replace('vmin', ''), 0) * Min(GCalcVpW, GCalcVpH) / 100
  else if Str.EndsWith('vmax') then
    Result := StrToFloatDef(Str.Replace('vmax', ''), 0) * Max(GCalcVpW, GCalcVpH) / 100
  else if Str.EndsWith('vh') then
    Result := StrToFloatDef(Str.Replace('vh', ''), 0) * GCalcVpH / 100
  else if Str.EndsWith('vw') then
    Result := StrToFloatDef(Str.Replace('vw', ''), 0) * GCalcVpW / 100
  else if Str.EndsWith('px') then
  begin
    Result := StrToFloatDef(Str.Replace('px', ''), 0);
  end
  else if Str.EndsWith('pt') then
  begin
    Result := StrToFloatDef(Str.Replace('pt', ''), 0) * 1.333;
  end
  else if Str.EndsWith('%') then
  begin
    // Percentage — a negative marker (decode with LengthPct). 0 < p <= 1.5 would
    // read as LEN_AUTO (-1), so small percentages use their own band.
    Result := StrToFloatDef(Str.Replace('%', ''), 0);
    if (Result > 0) and (Result <= 1.5) then Result := PCT_SMALL_BASE - Result
    else Result := -Result;
  end
  else
    Result := StrToFloatDef(Str, 0);
end;

class procedure TComputedStyle.ParseEdgeShorthand(const S: string; var E: TEdgeValues; EmSize: Single);
var
  Parts: TStringArray;
begin
  Parts := S.Trim.Split([' ']);
  case Length(Parts) of
    1: E.SetAll(ParseLength(Parts[0], EmSize));
    2: begin
         E.Top := ParseLength(Parts[0], EmSize);
         E.Bottom := E.Top;
         E.Right := ParseLength(Parts[1], EmSize);
         E.Left := E.Right;
       end;
    3: begin
         E.Top := ParseLength(Parts[0], EmSize);
         E.Right := ParseLength(Parts[1], EmSize);
         E.Left := E.Right;
         E.Bottom := ParseLength(Parts[2], EmSize);
       end;
  else
    if Length(Parts) >= 4 then
    begin
      E.Top := ParseLength(Parts[0], EmSize);
      E.Right := ParseLength(Parts[1], EmSize);
      E.Bottom := ParseLength(Parts[2], EmSize);
      E.Left := ParseLength(Parts[3], EmSize);
    end;
  end;
end;

{ font-stretch → a horizontal scale factor (synthetic). Keywords map to the CSS
  percentages; a bare <percentage> is used directly. }
function ParseFontStretch(const S: string): Single;
var v: string; p: Integer;
begin
  v := Trim(LowerCase(S));
  if v = 'ultra-condensed' then Exit(0.5);
  if v = 'extra-condensed' then Exit(0.625);
  if v = 'condensed' then Exit(0.75);
  if v = 'semi-condensed' then Exit(0.875);
  if v = 'semi-expanded' then Exit(1.125);
  if v = 'expanded' then Exit(1.25);
  if v = 'extra-expanded' then Exit(1.5);
  if v = 'ultra-expanded' then Exit(2.0);
  if v = 'normal' then Exit(1.0);
  p := Pos('%', v);
  if p > 0 then
  begin
    Result := StrToFloatDef(Trim(Copy(v, 1, p - 1)), 100) / 100;
    if Result < 0.3 then Result := 0.3 else if Result > 3 then Result := 3;
    Exit;
  end;
  Result := 1.0;
end;

{ Pull background-position / -size / -repeat out of a `background` shorthand once
  its url(...) has been removed (so the path's '/' doesn't split the size).
  Colour and other tokens are skipped. Mirrors the three longhand parsers. }
procedure ApplyBgShorthandParts(const S: string; EmSize: Single; var Style: TComputedStyle);
var
  low, posStr, sizeStr, t: string;
  slashPos, n: Integer;
  vals, szvals: TArray<string>;
  function IsNum(const x: string): Boolean;
  begin Result := (x <> '') and CharInSet(x[1], ['0'..'9', '.', '-', '+']); end;
  function IsPosTok(const x: string): Boolean;
  begin Result := (x = 'left') or (x = 'right') or (x = 'top') or (x = 'bottom')
                  or (x = 'center') or IsNum(x); end;
begin
  low := S.ToLower;
  // repeat keyword (check the compound forms before bare `repeat`)
  if low.Contains('no-repeat') then Style.BgRepeat := 'no-repeat'
  else if low.Contains('repeat-x') then Style.BgRepeat := 'repeat-x'
  else if low.Contains('repeat-y') then Style.BgRepeat := 'repeat-y'
  else if low.Contains('space') then Style.BgRepeat := 'space'
  else if low.Contains('round') then Style.BgRepeat := 'round'
  else if low.Contains('repeat') then Style.BgRepeat := 'repeat';
  // position [ / size ]: everything before the first '/' holds the position
  slashPos := S.IndexOf('/');
  if slashPos >= 0 then posStr := S.Substring(0, slashPos) else posStr := S;
  SetLength(vals, 0);
  for t in posStr.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty) do
    if IsPosTok(t) then begin SetLength(vals, Length(vals) + 1); vals[High(vals)] := t; end;
  n := Length(vals);
  if n >= 1 then
  begin
    if vals[0] = 'left' then Style.BgPosX := 0
    else if vals[0] = 'center' then begin Style.BgPosX := -50; if n = 1 then Style.BgPosY := -50; end
    else if vals[0] = 'right' then Style.BgPosX := -100
    else if vals[0] = 'top' then Style.BgPosY := 0            // a lone vertical keyword
    else if vals[0] = 'bottom' then Style.BgPosY := -100
    else Style.BgPosX := TComputedStyle.ParseLength(vals[0], EmSize);
    if n >= 2 then
    begin
      if vals[1] = 'top' then Style.BgPosY := 0
      else if vals[1] = 'center' then Style.BgPosY := -50
      else if vals[1] = 'bottom' then Style.BgPosY := -100
      else Style.BgPosY := TComputedStyle.ParseLength(vals[1], EmSize);
    end;
  end;
  // size: the token(s) right after '/', up to the first non-size token
  if slashPos >= 0 then
  begin
    sizeStr := S.Substring(slashPos + 1).Trim;
    SetLength(szvals, 0);
    for t in sizeStr.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty) do
      if (t = 'cover') or (t = 'contain') or (t = 'auto') or IsNum(t) then
      begin SetLength(szvals, Length(szvals) + 1); szvals[High(szvals)] := t; end
      else Break;                                            // stop at repeat/attachment/etc.
    if Length(szvals) = 1 then Style.BackgroundSize := szvals[0]
    else if Length(szvals) >= 2 then Style.BackgroundSize := szvals[0] + ' ' + szvals[1];
  end;
end;

type
  { Keeps the parent style itself, so its strings stay where they are and comparing
    the bytes is comparing the styles. }
  TStyleMemo = class
    Parent, Style: TComputedStyle;
    Sheet: TCSSStyleSheet;
  end;

var
  GMemoPass: Int64 = 0;              // 0: outside a layout, nothing is kept
  GMemoPasses: Int64 = 0;

function StyleMemoBegin: Int64;
begin
  Result := GMemoPass;
  Inc(GMemoPasses); GMemoPass := GMemoPasses;
end;

procedure StyleMemoEnd(Before: Int64);
begin
  GMemoPass := Before;
end;

class function TComputedStyle.ForTag(Tag: THTMLTag; const ParentStyle: TComputedStyle; StyleSheet: TCSSStyleSheet): TComputedStyle;
var
  m: TStyleMemo;
begin
  if (GMemoPass = 0) or (Tag = nil) or StyleMemoOff then Exit(WorkOut(Tag, ParentStyle, StyleSheet));
  m := TStyleMemo(Tag.FMemo);
  if (m <> nil) and (Tag.FMemoPass = GMemoPass) and (m.Sheet = StyleSheet) and
     (CompareByte(m.Parent, ParentStyle, SizeOf(TComputedStyle)) = 0) then Exit(m.Style);
  if m = nil then begin m := TStyleMemo.Create; Tag.FMemo := m; end;
  m.Style := WorkOut(Tag, ParentStyle, StyleSheet);
  m.Parent := ParentStyle; m.Sheet := StyleSheet; Tag.FMemoPass := GMemoPass;
  Result := m.Style;
end;

class function TComputedStyle.WorkOut(Tag: THTMLTag; const ParentStyle: TComputedStyle; StyleSheet: TCSSStyleSheet): TComputedStyle;
var
  TN, Temp, BtnClass: string;
  Level: Integer;
  BdrW: Single;
  CSSDecls: TCSSDeclarations;
begin
  Inc(StylesWorkedOut);
  // FPC port note: zero the fields the Delphi original left uninitialised
  // (see Default) for determinism.
  Result.BoxShadow.OffsetX := 0;
  Result.BoxShadow.OffsetY := 0;
  Result.BoxShadow.BlurRadius := 0;
  Result.BoxShadow.SpreadRadius := 0;
  Result.BoxShadow.Color := 0;
  Result.BoxShadow.Inset := False;
  Result.BoxShadow.Active := False;
  Result.BoxShadowCount := 0;
  Result.TextShadowOffsetX := 0;
  Result.TextShadowOffsetY := 0;
  Result.TextShadowBlur := 0;
  Result.TextShadowColor := 0;
  Result.BgGradientStart := 0;
  Result.BgGradientEnd := 0;
  Result.BgGradientAngle := 0;
  Result.TransformTranslateX := 0;
  Result.TransformTranslateY := 0;
  Result.TransformTranslateXPct := 0;
  Result.TransformTranslateYPct := 0;
  Result.TransformRotate := 0;
  Result.AnimName := ''; Result.AnimDuration := 0; Result.AnimDelay := 0; Result.AnimIterCount := 1; Result.AnimTiming := 'ease'; Result.AnimDirection := 'normal'; Result.TransitionDuration := 0; Result.TransitionDelay := 0; Result.TransitionTiming := 'ease'; Result.TransitionProp := 'all';

  // Inherit from parent
  Result.FontFamily := ParentStyle.FontFamily;
  Result.FontSize := ParentStyle.FontSize;
  Result.Bold := ParentStyle.Bold;
  Result.FontWeight := ParentStyle.FontWeight;
  Result.Italic := ParentStyle.Italic;
  Result.Color := ParentStyle.Color;
  Result.TextAlign := ParentStyle.TextAlign;
  Result.TextJustify := ParentStyle.TextJustify;
  Result.TextAlignSet := False;                        // not inherited (re-evaluated per element)
  Result.TextAlignLast := ParentStyle.TextAlignLast;   // inherited
  Result.TabSize := ParentStyle.TabSize;               // inherited
  Result.Direction := ParentStyle.Direction;           // inherited
  Result.BidiForce := ParentStyle.BidiForce;           // <bdo>/<bdi> apply to all descendant text
  Result.BidiOverride := ParentStyle.BidiOverride;
  Result.WritingMode := ParentStyle.WritingMode;   // inherited
  Result.TextOrientation := ParentStyle.TextOrientation;   // inherited
  Result.LineHeight := ParentStyle.LineHeight;
  Result.WhiteSpace := ParentStyle.WhiteSpace;
  Result.TextWrap := ParentStyle.TextWrap;
  Result.TextEmphasisStyle := ParentStyle.TextEmphasisStyle;   // inherited
  Result.TextEmphasisColor := ParentStyle.TextEmphasisColor;
  Result.TextEmphasisOver := ParentStyle.TextEmphasisOver;
  Result.UserSelect := ParentStyle.UserSelect;   // inherited
  Result.ListStyleType := ParentStyle.ListStyleType;
  Result.ListStyleImage := ParentStyle.ListStyleImage;   // inherited
  Result.TextTransform := ParentStyle.TextTransform;
  Result.SmallCaps := ParentStyle.SmallCaps;   // inherited
  Result.FontStretch := ParentStyle.FontStretch;   // inherited
  Result.LetterSpacing := ParentStyle.LetterSpacing;
  Result.WordSpacing := ParentStyle.WordSpacing;
  Result.ListStyleInside := ParentStyle.ListStyleInside;
  Result.TextIndent := ParentStyle.TextIndent;
  Result.Quotes := ParentStyle.Quotes;   // inherited
  Result.Visibility := ParentStyle.Visibility;
  Result.WordBreak := ParentStyle.WordBreak;
  Result.OverflowWrap := ParentStyle.OverflowWrap;
  Result.Hyphens := ParentStyle.Hyphens;   // inherited
  Result.CaptionSide := ParentStyle.CaptionSide;  // inherited
  Result.TableLayout := '';                        // not inherited
  Result.EmptyCells := ParentStyle.EmptyCells;     // inherited
  Result.VerticalAlign := 'baseline';

  // Non-inherited defaults
  Result.BackgroundColor := TAlphaColors.Null;
  Result.TextDecoration := 'none';
  Result.TextDecorationStyle := 'solid';
  Result.TextDecorationColor := 0;
  Result.UnderThickness := 0; Result.UnderOffset := 0;
  Result.TextEmphasisStyle := ''; Result.TextEmphasisColor := 0; Result.TextEmphasisOver := True;
  Result.Margin.Clear;
  Result.Padding.Clear;
  Result.SetBorderColor(TAlphaColors.Black);
  Result.BorderWidths.Clear;
  Result.BorderStyle := 'solid';
  Result.BorderRadius := -1;
  Result.BorderRadii[0] := -1;
  Result.BorderRadii[1] := -1;
  Result.BorderRadii[2] := -1;
  Result.BorderRadii[3] := -1;
  Result.BorderRadiiPct[0] := False;
  Result.BorderRadiiPct[1] := False;
  Result.BorderRadiiPct[2] := False;
  Result.BorderRadiiPct[3] := False;
  Result.ExplicitWidth := -1;
  Result.ExplicitHeight := -1;
  Result.AspectRatio := 0;
  Result.Display := 'inline';
  Result.BoxSizing := 'content-box';
  Result.CSSCursor := '';
  Result.Opacity := 1.0;
  Result.MinWidth := -1;
  Result.MaxWidth := -1;
  Result.MinHeight := -1;
  Result.MaxHeight := -1;
  Result.Overflow := 'visible';
  Result.Resize := 'none';   // not inherited; UserSelect inherited above
  Result.OverflowX := 'visible';
  Result.OverflowY := 'visible';
  Result.TextOverflow := 'clip'; Result.LineClamp := 0;
  Result.ObjectFit := 'fill';
  Result.ObjectPosition := '';
  Result.BackgroundImage := '';
  Result.BackgroundSize := 'auto';
  Result.CSSPosition := 'static';
  Result.ZIndex := 0;
  Result.CSSTop := -9999;
  Result.CSSLeft := -9999;
  Result.CSSRight := -9999;
  Result.CSSBottom := -9999;
  Result.OutlineWidth := 0;
  Result.OutlineColor := TAlphaColors.Null;
  Result.OutlineStyle := 'none';
  Result.OutlineOffset := 0;
  Result.CSSFloat := 'none';
  Result.FlexDirection := 'row';
  Result.FlexWrap := 'nowrap';
  Result.JustifyContent := 'flex-start';
  Result.AlignItems := 'stretch';
  Result.AlignContent := 'stretch';
  Result.FlexGrow := 0;
  Result.FlexShrink := 1;
  Result.FlexBasis := -1;
  Result.FlexGap := 0;
  Result.AlignSelf := ''; Result.JustifyItems := ''; Result.JustifySelf := ''; Result.CSSOrder := 0;
  Result.GridTemplateColumns := ''; Result.GridTemplateRows := ''; Result.GridAutoRows := '';
  Result.GridColumn := ''; Result.GridRow := ''; Result.GridTemplateAreas := ''; Result.GridArea := '';
  Result.RowGap := 0; Result.ColGap := 0;
  Result.ColumnCount := 0; Result.ColumnWidth := -1;
  Result.ColumnRuleWidth := 0; Result.ColumnRuleColor := TAlphaColors.Null; Result.ColumnRuleStyle := 'none';
  Result.ColumnSpan := '';
  Result.TextShadowActive := False;
  Result.BgPosX := 0;
  Result.BgPosY := 0;
  Result.BgRepeat := 'no-repeat';
  Result.BgGradientActive := False;
  Result.BgGradientRadial := False;
  Result.BgGradientConic := False;
  Result.BgGradientRepeating := False;
  Result.BgGradientPeriodPx := 0;
  Result.GradStopCount := 0;
  Result.BackgroundClipText := False;
  Result.AppearanceNone := False;
  Result.AccentColor := 0; Result.CaretColor := 0; Result.BackgroundExplicit := False; Result.PointerEventsNone := False; Result.BorderCollapse := False; Result.BorderSpacing := 0;
  Result.TransformActive := False;
  Result.TransformScaleX := 1;
  Result.TransformSkewX := 0; Result.TransformSkewY := 0; Result.TransformOriginX := -50; Result.TransformOriginY := -50;
  Result.TransformMatrixSet := False;
  Result.Transform3DSet := False;
  Result.Perspective := 0; Result.PerspectiveOriginX := -50; Result.PerspectiveOriginY := -50;
  Result.Preserve3D := False; Result.BackfaceHidden := False;
  Result.ClipPath := '';
  Result.Filter := ''; Result.BackdropFilter := ''; Result.MaskImage := ''; Result.MixBlendMode := ''; Result.BackgroundBlendMode := '';
  Result.TransformScaleY := 1;
  Result.CSSClear := 'none';

  if Tag = nil then Exit;
  TN := Tag.TagName.ToLower;

  // Text node — pure inline
  if TN = '#text' then
  begin
    Result.Display := 'inline';
    Exit;
  end;

  // User-agent defaults per tag
  if THTMLParser.IsBlockTag(TN) then
    Result.Display := 'block';

  // Headings
  if (Length(TN) = 2) and (TN[1] = 'h') and CharInSet(TN[2], ['1'..'6']) then
  begin
    Level := Ord(TN[2]) - Ord('0');
    case Level of
      1: Result.FontSize := 32;
      2: Result.FontSize := 24;
      3: Result.FontSize := 19;
      4: Result.FontSize := 16;
      5: Result.FontSize := 13;
      6: Result.FontSize := 11;
    end;
    Result.Bold := True;
    Result.Margin.Top := Result.FontSize * 0.67;
    Result.Margin.Bottom := Result.FontSize * 0.67;
  end
  else if TN = 'p' then
  begin
    Result.Margin.Top := ParentStyle.FontSize * 0.5;
    Result.Margin.Bottom := ParentStyle.FontSize * 0.5;
  end
  else if TN = 'blockquote' then
  begin
    Result.Margin.Top := ParentStyle.FontSize;
    Result.Margin.Bottom := ParentStyle.FontSize;
    Result.Margin.Left := 40;
    Result.Padding.Left := 10;
    Result.SetBorderWidth(3);
    Result.SetBorderColor(TAlphaColors.Lightgray);
  end
  else if TN = 'pre' then
  begin
    Result.FontFamily := 'Courier New';
    Result.BackgroundColor := $FFF5F5F5;
    Result.Padding.SetAll(8);
    Result.WhiteSpace := 'pre';
    Result.Margin.Top := ParentStyle.FontSize * 0.5;
    Result.Margin.Bottom := ParentStyle.FontSize * 0.5;
  end
  else if TN = 'code' then
  begin
    Result.FontFamily := 'Courier New';
    Result.BackgroundColor := $FFF0F0F0;
    Result.Padding.Left := 3;
    Result.Padding.Right := 3;
  end
  else if TN = 'codearea' then
  begin
    // a code editor control: dark editor theme by default (author may override),
    // monospace, preformatted. An opaque default background means the control
    // chrome won't substitute the light UA surface (see ApplyControlChrome).
    Result.FontFamily := 'Courier New';
    Result.FontSize := 14;
    Result.BackgroundColor := $FF1E1E1E;
    Result.Color := $FFD4D4D4;
    Result.WhiteSpace := 'pre';
    Result.Padding.SetAll(12);
    Result.SetBorderWidth(1);
    Result.SetBorderColor($FF333333);
    Result.BorderRadius := 8;
    Result.BackgroundExplicit := True;   // keep the dark bg through control chrome
  end
  else if (TN = 'b') or (TN = 'strong') then
    Result.Bold := True
  else if (TN = 'i') or (TN = 'em') then
    Result.Italic := True
  else if TN = 'u' then
    Result.TextDecoration := 'underline'
  else if (TN = 'del') or (TN = 's') or (TN = 'strike') then
    Result.TextDecoration := 'line-through'
  else if TN = 'a' then
  begin
    Result.Color := $FF0066CC;
    Result.TextDecoration := 'underline';
  end
  else if TN = 'mark' then
    Result.BackgroundColor := $FFFFFF00
  else if TN = 'small' then
    Result.FontSize := ParentStyle.FontSize * 0.85
  else if TN = 'sub' then
  begin
    Result.FontSize := ParentStyle.FontSize * 0.75;
    Result.VerticalAlign := 'sub';
  end
  else if TN = 'sup' then
  begin
    Result.FontSize := ParentStyle.FontSize * 0.75;
    Result.VerticalAlign := 'super';
  end
  else if (TN = 'ul') or (TN = 'menu') then
  begin
    Result.Margin.Top := ParentStyle.FontSize * 0.5;
    Result.Margin.Bottom := ParentStyle.FontSize * 0.5;
    Result.Padding.Left := 32;
    Result.ListStyleType := 'disc';
  end
  else if TN = 'ol' then
  begin
    Result.Margin.Top := ParentStyle.FontSize * 0.5;
    Result.Margin.Bottom := ParentStyle.FontSize * 0.5;
    Result.Padding.Left := 32;
    Result.ListStyleType := 'decimal';
  end
  else if TN = 'li' then
  begin
    Result.Display := 'list-item';
    Result.Margin.Top := 2;
    Result.Margin.Bottom := 2;
  end
  else if TN = 'table' then
    Result.Display := 'table'  // no UA margin (browsers give tables none)
  else if TN = 'tr' then
    Result.Display := 'table-row'
  else if (TN = 'td') then
  begin
    Result.Display := 'table-cell';
    Result.Padding.SetAll(4);
  end
  else if (TN = 'th') then
  begin
    Result.Display := 'table-cell';
    Result.Bold := True;
    Result.TextAlign := TTextAlign.Center;
    Result.Padding.SetAll(4);
  end
  else if (TN = 'thead') or (TN = 'tbody') or (TN = 'tfoot') then
    Result.Display := 'table-row'  // group — treated as pass-through
  else if TN = 'caption' then
  begin
    Result.Display := 'block';
    Result.TextAlign := TTextAlign.Center;
    Result.Padding.SetAll(2);
  end
  else if TN = 'figure' then
  begin
    Result.Display := 'block';
    Result.Margin.Top := ParentStyle.FontSize;    // UA: 1em 40px
    Result.Margin.Bottom := ParentStyle.FontSize;
    Result.Margin.Left := 40;
    Result.Margin.Right := 40;
  end
  else if TN = 'address' then
  begin
    Result.Display := 'block';
    Result.Italic := True;                         // UA: font-style italic
  end
  else if TN = 'video' then
  begin
    // A shell-owned native player sits on top; the core reserves a correctly
    // sized box (HTML default intrinsic size 300x150). A `poster` image shows
    // through until the native player draws; otherwise a black poster area.
    Result.Display := 'inline-block';
    Result.BackgroundColor := $FF000000;
    if Tag.HasAttribute('poster') then
    begin
      Result.BackgroundImage := Tag.GetAttribute('poster');
      Result.BackgroundSize := 'cover';
    end;
    if Result.ExplicitWidth < 0 then Result.ExplicitWidth := 300;
    if Result.ExplicitHeight < 0 then Result.ExplicitHeight := 150;
  end
  else if TN = 'iframe' then
  begin
    // External web content: the shell overlays the OS's own web view (WKWebView,
    // WebView2, WebKitGTK, android.webkit.WebView) on the content box; the core
    // only reserves the box. HTML default intrinsic size 300x150 with the UA's
    // 2px frame border. A shell without a web view leaves the white box showing.
    Result.Display := 'inline-block';
    Result.BackgroundColor := $FFFFFFFF;
    Result.SetBorderColor($FF8F8F8F);
    Result.SetBorderWidth(2);
    if Result.ExplicitWidth < 0 then Result.ExplicitWidth := 300;
    if Result.ExplicitHeight < 0 then Result.ExplicitHeight := 150;
  end
  else if TN = 'camera-view' then
  begin
    // A shell-owned live camera preview sits on top (StartCameraPreview); the
    // core reserves a correctly sized placeholder box, black until the native
    // preview draws. Same overlay model as <video>. HTML default intrinsic size
    // 300x150; a shell without a camera leaves the black box showing.
    Result.Display := 'inline-block';
    Result.BackgroundColor := $FF000000;
    if Result.ExplicitWidth < 0 then Result.ExplicitWidth := 300;
    if Result.ExplicitHeight < 0 then Result.ExplicitHeight := 150;
  end
  else if TN = 'audio' then
  begin
    // shell-owned native audio player over a core placeholder box. Only shown
    // with `controls` (a bare <audio> is display:none, like a browser). The
    // control-bar intrinsic size is 300x54.
    if Tag.HasAttribute('controls') then
    begin
      Result.Display := 'inline-block';
      Result.BackgroundColor := $FFF1F3F4;      // light control-bar backing
      if Result.ExplicitWidth < 0 then Result.ExplicitWidth := 300;
      if Result.ExplicitHeight < 0 then Result.ExplicitHeight := 54;
    end
    else
      Result.Display := 'none';
  end
  else if TN = 'canvas' then
  begin
    // core-rendered drawing surface (Tina4Canvas2D painter); HTML default 300x150
    Result.Display := 'inline-block';
    if Result.ExplicitWidth < 0 then Result.ExplicitWidth := 300;
    if Result.ExplicitHeight < 0 then Result.ExplicitHeight := 150;
  end
  else if TN = 'lottie' then
  begin
    // Tina4 custom: a core-rendered Lottie animation (inline JSON content)
    Result.Display := 'inline-block';
    if Result.ExplicitWidth < 0 then Result.ExplicitWidth := 240;
    if Result.ExplicitHeight < 0 then Result.ExplicitHeight := 240;
  end
  else if TN = 'dialog' then
  begin
    // UA: dialog:not([open]) { display:none }. An open dialog is a bordered,
    // padded box on a white ground (modal backdrop/centering needs scripting).
    if Tag.HasAttribute('open') then
    begin
      Result.Display := 'block';
      Result.SetBorderWidth(2);
      Result.SetBorderColor($FF000000);
      Result.Padding.SetAll(12);
      Result.BackgroundColor := $FFFFFFFF;
    end
    else
      Result.Display := 'none';
  end
  else if TN = 'hr' then
  begin
    Result.Margin.Top := 8;
    Result.Margin.Bottom := 8;
    Result.ExplicitHeight := 1;        // a 1px horizontal rule …
    Result.BackgroundColor := $FFC7C7CC; // … painted as a thin grey line
  end
  else if (TN = 'template') or (TN = 'datalist') then
    Result.Display := 'none'           // inert: parsed but never rendered
  else if TN = 'br' then
    Result.Display := 'inline'
  else if TN = 'img' then
    Result.Display := 'inline'
  else if (TN = 'input') or (TN = 'button') or (TN = 'textarea') or (TN = 'select') then
    Result.Display := 'inline-block'  // UA default; .form-control etc. may set 'block'
  else if TN = 'dt' then
    Result.Bold := True
  else if TN = 'dd' then
    Result.Margin.Left := 40
  else if TN = 'kbd' then
  begin
    Result.FontFamily := 'Courier New';
    Result.FontSize := ParentStyle.FontSize * 0.9;
    Result.BackgroundColor := $FFF0F0F0;
    Result.SetBorderColor($FFCCCCCC);
    Result.SetBorderWidth(1);
    Result.BorderRadius := 3;
    Result.Padding.SetAll(2);
  end
  else if TN = 'abbr' then
    Result.TextDecoration := 'underline'
  else if TN = 'ins' then
    Result.TextDecoration := 'underline'
  else if TN = 'summary' then
  begin
    Result.Display := 'block';
    Result.Padding.Left := 18;   // room for the disclosure triangle
    Result.Bold := True;
  end
  else if (TN = 'cite') or (TN = 'dfn') then
    Result.Italic := True
  else if (TN = 'var') then
  begin
    Result.Italic := True;
    Result.FontFamily := 'Courier New';
  end
  else if TN = 'samp' then
    Result.FontFamily := 'Courier New'
  else if TN = 'fieldset' then
  begin
    Result.SetBorderColor($FF808080);
    Result.SetBorderWidth(2);
    Result.BorderRadius := 4;
    Result.Padding.SetAll(10);
    Result.Margin.Top := 8;
    Result.Margin.Bottom := 8;
  end
  else if TN = 'legend' then
  begin
    // The legend straddles the fieldset's top border and masks the segment
    // behind it (the classic notch): a negative top margin lifts it onto the
    // border line, and its own background — painted after the border — cuts the
    // gap. Inherit the parent's background so the notch matches the page; fall
    // back to white when transparent.
    Result.Bold := True;
    Result.Padding.Left := 6;
    Result.Padding.Right := 6;
    Result.Margin.Top := -(Result.FontSize * 0.6 + 2);   // lift onto the border
    if (ParentStyle.BackgroundColor shr 24) > 0 then
      Result.BackgroundColor := ParentStyle.BackgroundColor
    else
      Result.BackgroundColor := $FFFFFFFF;
  end;

  // HTML attribute overrides
  if Tag.HasAttribute('width') then
    Result.ExplicitWidth := ParseLength(Tag.GetAttribute('width'), Result.FontSize);
  if Tag.HasAttribute('height') then
    Result.ExplicitHeight := ParseLength(Tag.GetAttribute('height'), Result.FontSize);
  if Tag.HasAttribute('bgcolor') then
    Result.BackgroundColor := ParseColor(Tag.GetAttribute('bgcolor'));
  if Tag.HasAttribute('dir') then   // the HTML dir="rtl"/"ltr" attribute (bidi)
    Result.Direction := LowerCase(Tag.GetAttribute('dir'));
  if Tag.HasAttribute('align') then
  begin
    Temp := Tag.GetAttribute('align').ToLower;
    if Temp = 'center' then Result.TextAlign := TTextAlign.Center
    else if Temp = 'right' then Result.TextAlign := TTextAlign.Trailing;
  end;
  if Tag.HasAttribute('border') then
  begin
    BdrW := StrToFloatDef(Tag.GetAttribute('border'), 0);
    Result.SetBorderWidth(BdrW);
    if BdrW > 0 then
      Result.SetBorderColor(TAlphaColors.Black);
  end;

  // Stylesheet rules (lower priority than inline)
  if Assigned(StyleSheet) then
  begin
    CSSDecls := TCSSDeclarations.Create;
    try
      StyleSheet.ApplyTo(Tag, CSSDecls);
      if CSSDecls.Count > 0 then
        ApplyDeclarations(CSSDecls, Result, ParentStyle);
    finally
      CSSDecls.Free;
    end;
  end;

  // Inline style overrides (highest priority). Pass the sheet's global custom
  // properties so an inline var(--brand) resolves against :root design tokens.
  if Tag.Style.Count > 0 then
    if StyleSheet <> nil then
      ApplyDeclarations(Tag.Style, Result, ParentStyle, StyleSheet.CustomProps)
    else
      ApplyDeclarations(Tag.Style, Result, ParentStyle, nil);

  // the `hidden` attribute is equivalent to display:none
  if Tag.HasAttribute('hidden') then
    Result.Display := 'none';

  // Bootstrap button class fallback — for non-native elements (span, div, a)
  // that have btn classes. Always apply layout properties; only apply colors
  // when CSS variable resolution didn't provide them.
  if not SameText(TN, 'button') and not SameText(TN, 'input') and
     not SameText(TN, '#text') then
  begin
    BtnClass := Tag.GetAttribute('class', '').ToLower;
    if BtnClass.Contains('btn-primary') or BtnClass.Contains('btn-secondary') or
       BtnClass.Contains('btn-success') or BtnClass.Contains('btn-danger') or
       BtnClass.Contains('btn-warning') or BtnClass.Contains('btn-info') or
       BtnClass.Contains('btn-dark') or BtnClass.Contains('btn-light') then
    begin
      // Color fallback — only when CSS didn't provide a background
      if Result.BackgroundColor = TAlphaColors.Null then
      begin
        if BtnClass.Contains('btn-primary') then begin Result.BackgroundColor := $FF0D6EFD; Result.Color := TAlphaColors.White; end
        else if BtnClass.Contains('btn-secondary') then begin Result.BackgroundColor := $FF6C757D; Result.Color := TAlphaColors.White; end
        else if BtnClass.Contains('btn-success') then begin Result.BackgroundColor := $FF198754; Result.Color := TAlphaColors.White; end
        else if BtnClass.Contains('btn-danger') then begin Result.BackgroundColor := $FFDC3545; Result.Color := TAlphaColors.White; end
        else if BtnClass.Contains('btn-warning') then begin Result.BackgroundColor := $FFFFC107; Result.Color := TAlphaColors.Black; end
        else if BtnClass.Contains('btn-info') then begin Result.BackgroundColor := $FF0DCAF0; Result.Color := TAlphaColors.Black; end
        else if BtnClass.Contains('btn-dark') then begin Result.BackgroundColor := $FF212529; Result.Color := TAlphaColors.White; end
        else if BtnClass.Contains('btn-light') then begin Result.BackgroundColor := $FFF8F9FA; Result.Color := TAlphaColors.Black; end;
      end;
      // Layout properties — always apply as defaults
      if Result.Display <> 'inline-block' then
        Result.Display := 'inline-block';
      Result.TextAlign := TTextAlign.Center;
      if (Result.Padding.Top = 0) and (Result.Padding.Bottom = 0) then
      begin
        Result.Padding.Top := 6;    // 0.375rem ~ 6px
        Result.Padding.Bottom := 6;
        Result.Padding.Left := 12;  // 0.75rem ~ 12px
        Result.Padding.Right := 12;
      end;
      if Result.BorderRadius < 0 then
        Result.BorderRadius := 6;   // 0.375rem ~ 6px
    end;
  end;

  { RBAC guard: an element gated by data-role/data-perm the user lacks is hidden
    (display:none → not laid out, not hit-tested). Uses the injected hook so the
    core needs no auth dependency; nil hook = everything allowed. }
  if Assigned(GAccessCheck) and
     ((Tag.GetAttribute('data-role', '') <> '') or (Tag.GetAttribute('data-perm', '') <> '')) and
     (not GAccessCheck(Tag.GetAttribute('data-role', ''), Tag.GetAttribute('data-perm', ''))) then
    Result.Display := 'none';
end;

class procedure TComputedStyle.ExtractBgImageUrl(const Value: string; out Url: string);
var
  S: string;
  P1, P2: Integer;
begin
  Url := '';
  S := Value.Trim;
  P1 := S.ToLower.IndexOf('url(');
  if P1 < 0 then Exit;
  P2 := S.LastIndexOf(')');
  if P2 <= P1 + 4 then Exit;
  Url := S.Substring(P1 + 4, P2 - P1 - 4).Trim;
  // Strip quotes
  if (Url.Length >= 2) and ((Url.Chars[0] = '''') or (Url.Chars[0] = '"')) then
    Url := Url.Substring(1, Url.Length - 2);
end;

{ Split on commas that are NOT inside parentheses, so rgb(…)/var(…) stops in a
  gradient argument list survive intact. }
function SplitTopLevelCommas(const S: string): TStringArray;
var
  i, depth, start, n: Integer;
begin
  SetLength(Result, 0);
  depth := 0; start := 1; n := 0;
  for i := 1 to Length(S) do
  begin
    if S[i] = '(' then Inc(depth)
    else if S[i] = ')' then Dec(depth)
    else if (S[i] = ',') and (depth = 0) then
    begin
      SetLength(Result, n + 1);
      Result[n] := Copy(S, start, i - start); Inc(n);
      start := i + 1;
    end;
  end;
  SetLength(Result, n + 1);
  Result[n] := Copy(S, start, Length(S) - start + 1);
end;

{ Parse one gradient colour stop ("#fff", "var(--x)", "red 50%") and append it
  to the style's stop arrays (capped at 8). }
{ Is `s` a gradient stop POSITION token (a %, a length, or a bare number)? }
function IsGradPos(const s: string): Boolean;
var t: string;
begin
  t := Trim(s).ToLower;
  Result := (t <> '') and (t.EndsWith('%') or t.EndsWith('px') or t.EndsWith('em') or
    t.EndsWith('rem') or t.EndsWith('vw') or t.EndsWith('vh') or (StrToFloatDef(t, 1e30) <> 1e30));
end;

{ A stop position → a 0..1 fraction. Percentages resolve exactly; a length has no
  gradient span at parse time, so it becomes `auto` (-1) and is spread evenly. }
function GradPosFrac(const s: string): Single;
var t: string;
begin
  t := Trim(s).ToLower;
  if t.EndsWith('%') then Result := StrToFloatDef(Copy(t, 1, Length(t) - 1), -100) / 100
  else Result := -1;   // px/em stops: no span known here → auto
end;

{ Parse one gradient stop: `<color> [pos [pos]]`. A colour with no positions is
  auto; one position sets it; TWO positions (e.g. `#333 0 8px`, the stripe syntax)
  emit the colour twice, at each position — never feed the positions to ParseColor
  (which would return black). }
procedure ParseGradientStop(const S: string; var Style: TComputedStyle);
var
  t, colStr: string;
  toks: TStringArray;
  i, nPos: Integer;
  col: TAlphaColor;
begin
  if Style.GradStopCount >= 8 then Exit;
  t := Trim(S);
  if t = '' then Exit;
  toks := t.Split([' '], TStringSplitOptions.ExcludeEmpty);
  // trailing 1-2 tokens that look like positions belong to the stop, not the colour
  nPos := 0;
  while (Length(toks) - 1 - nPos >= 1) and (nPos < 2) and IsGradPos(toks[High(toks) - nPos]) do
    Inc(nPos);
  colStr := '';
  for i := 0 to High(toks) - nPos do colStr := colStr + toks[i] + ' ';
  col := TComputedStyle.ParseColor(Trim(colStr));
  if nPos = 0 then
  begin
    Style.GradStopColors[Style.GradStopCount] := col;
    Style.GradStopPos[Style.GradStopCount] := -1;
    Style.GradStopPosPx[Style.GradStopCount] := -1;
    Inc(Style.GradStopCount);
  end
  else
    for i := High(toks) - nPos + 1 to High(toks) do
    begin
      if Style.GradStopCount >= 8 then Break;
      Style.GradStopColors[Style.GradStopCount] := col;
      Style.GradStopPos[Style.GradStopCount] := GradPosFrac(toks[i]);
      if Trim(toks[i]).ToLower.EndsWith('px') then
        Style.GradStopPosPx[Style.GradStopCount] :=
          StrToFloatDef(Copy(Trim(toks[i]), 1, Length(Trim(toks[i])) - 2), -1)
      else
        Style.GradStopPosPx[Style.GradStopCount] := -1;
      Inc(Style.GradStopCount);
    end;
end;

{ transform-origin token → px (>=0) or a %-marker (<-1.5: -50 = 50%). Keywords
  left/top=0, center=50%, right/bottom=100%. }
function OriginToken(const S: string; IsX: Boolean): Single;
begin
  if (S = 'left') or (S = 'top') then Result := 0
  else if S = 'center' then Result := -50
  else if (S = 'right') or (S = 'bottom') then Result := -100
  else if S.EndsWith('%') then Result := -StrToFloatDef(Copy(S, 1, Length(S) - 1), 50)
  else Result := TComputedStyle.ParseLength(S, 16);
end;

{ Parse an `aspect-ratio` value: "16 / 9", a bare number "1.5", or "auto" (0). }
function ParseAspectRatio(const S: string): Single;
var t: string; p: Integer; aw, ah: Single;
begin
  Result := 0;
  t := Trim(LowerCase(S));
  if (t = '') or (t = 'auto') then Exit;
  p := Pos('/', t);
  if p > 0 then
  begin
    aw := StrToFloatDef(Trim(Copy(t, 1, p - 1)), 0);
    ah := StrToFloatDef(Trim(Copy(t, p + 1, MaxInt)), 0);
    if (aw > 0) and (ah > 0) then Result := aw / ah;
  end
  else
  begin
    aw := StrToFloatDef(t, 0);
    if aw > 0 then Result := aw;
  end;
end;

{ 4x4 row-major matrix helpers for 3D transforms. A point is a column vector
  (x,y,z,1); the transformed point is M·p, so M[r*4+c] multiplies p[c]. }
procedure Mat4Identity(out M: array of Single);
var i: Integer;
begin
  for i := 0 to 15 do M[i] := 0;
  M[0] := 1; M[5] := 1; M[10] := 1; M[15] := 1;
end;

procedure Mat4Mul(const A, B: array of Single; out MR: array of Single);
var rr, cc, kk: Integer; s: Single; T: array[0..15] of Single;
begin
  for rr := 0 to 3 do
    for cc := 0 to 3 do
    begin
      s := 0;
      for kk := 0 to 3 do s := s + A[rr*4+kk] * B[kk*4+cc];
      T[rr*4+cc] := s;
    end;
  for rr := 0 to 15 do MR[rr] := T[rr];
end;

{ Parse a CSS transform chain into a 4x4 matrix. Returns True when the chain
  contains a 3D function (rotateX/Y, translateZ, perspective(), matrix3d, …) —
  the caller then drives the perspective-warp path. `Vw` is the viewport width
  for %-relative translate. }
function Build3DTransform(const Chain: string; out M: array of Single): Boolean;
var
  s, fn, argstr: string;
  i, p, q, depth: Integer;
  args: TStringArray;
  cur, tmp: array[0..15] of Single;

  function Num(const V: string; Def: Single): Single;
  var t: string;
  begin
    t := Trim(V);
    t := StringReplace(t, 'px', '', [rfReplaceAll, rfIgnoreCase]);
    if t.EndsWith('deg') then t := Copy(t, 1, Length(t) - 3);
    Result := StrToFloatDef(t, Def);
  end;
  function Ang(const V: string): Single;   // radians from a CSS angle
  var t: string;
  begin
    t := Trim(LowerCase(V));
    if t.EndsWith('rad') then Result := StrToFloatDef(Copy(t,1,Length(t)-3), 0)
    else if t.EndsWith('turn') then Result := StrToFloatDef(Copy(t,1,Length(t)-4), 0) * 2 * Pi
    else begin if t.EndsWith('deg') then t := Copy(t,1,Length(t)-3); Result := StrToFloatDef(t, 0) * Pi / 180; end;
  end;
  procedure Apply(const N: array of Single);
  var k: Integer;
  begin Mat4Mul(cur, N, tmp); for k := 0 to 15 do cur[k] := tmp[k]; end;

begin
  Result := False;
  Mat4Identity(cur);
  s := LowerCase(Chain);
  p := 1;
  while p <= Length(s) do
  begin
    while (p <= Length(s)) and not (s[p] in ['a'..'z']) do Inc(p);
    if p > Length(s) then Break;
    q := p;
    while (q <= Length(s)) and (s[q] in ['a'..'z','0'..'9']) do Inc(q);
    fn := Copy(s, p, q - p);
    if (q > Length(s)) or (s[q] <> '(') then begin p := q + 1; Continue; end;
    Inc(q); depth := 1; argstr := '';
    while (q <= Length(s)) and (depth > 0) do
    begin
      if s[q] = '(' then Inc(depth)
      else if s[q] = ')' then begin Dec(depth); if depth = 0 then Break; end;
      argstr := argstr + s[q]; Inc(q);
    end;
    p := q + 1;
    args := argstr.Split([',']);
    Mat4Identity(tmp);
    if fn = 'perspective' then
    begin
      Result := True; Mat4Identity(tmp);
      if Num(args[0], 0) <> 0 then tmp[14] := -1 / Num(args[0], 1);
      Apply(tmp);
    end
    else if fn = 'rotatex' then
    begin
      Result := True; Mat4Identity(tmp);
      tmp[5] := Cos(Ang(args[0])); tmp[6] := -Sin(Ang(args[0]));
      tmp[9] := Sin(Ang(args[0])); tmp[10] := Cos(Ang(args[0]));
      Apply(tmp);
    end
    else if fn = 'rotatey' then
    begin
      Result := True; Mat4Identity(tmp);
      tmp[0] := Cos(Ang(args[0])); tmp[2] := Sin(Ang(args[0]));
      tmp[8] := -Sin(Ang(args[0])); tmp[10] := Cos(Ang(args[0]));
      Apply(tmp);
    end
    else if (fn = 'rotatez') or (fn = 'rotate') then
    begin
      Mat4Identity(tmp);
      tmp[0] := Cos(Ang(args[0])); tmp[1] := -Sin(Ang(args[0]));
      tmp[4] := Sin(Ang(args[0])); tmp[5] := Cos(Ang(args[0]));
      Apply(tmp);
    end
    else if fn = 'translatez' then
    begin Result := True; Mat4Identity(tmp); tmp[11] := Num(args[0], 0); Apply(tmp); end
    else if fn = 'translate3d' then
    begin
      Result := True; Mat4Identity(tmp);
      tmp[3] := Num(args[0], 0);
      if Length(args) > 1 then tmp[7] := Num(args[1], 0);
      if Length(args) > 2 then tmp[11] := Num(args[2], 0);
      Apply(tmp);
    end
    else if fn = 'translate' then
    begin
      Mat4Identity(tmp); tmp[3] := Num(args[0], 0);
      if Length(args) > 1 then tmp[7] := Num(args[1], 0);
      Apply(tmp);
    end
    else if fn = 'translatex' then begin Mat4Identity(tmp); tmp[3] := Num(args[0], 0); Apply(tmp); end
    else if fn = 'translatey' then begin Mat4Identity(tmp); tmp[7] := Num(args[0], 0); Apply(tmp); end
    else if fn = 'scale3d' then
    begin
      Result := True; Mat4Identity(tmp); tmp[0] := Num(args[0],1);
      if Length(args) > 1 then tmp[5] := Num(args[1],1);
      if Length(args) > 2 then tmp[10] := Num(args[2],1);
      Apply(tmp);
    end
    else if fn = 'scalez' then begin Result := True; Mat4Identity(tmp); tmp[10] := Num(args[0],1); Apply(tmp); end
    else if fn = 'scale' then
    begin
      Mat4Identity(tmp); tmp[0] := Num(args[0],1);
      if Length(args) > 1 then tmp[5] := Num(args[1],1) else tmp[5] := Num(args[0],1);
      Apply(tmp);
    end
    else if fn = 'scalex' then begin Mat4Identity(tmp); tmp[0] := Num(args[0],1); Apply(tmp); end
    else if fn = 'scaley' then begin Mat4Identity(tmp); tmp[5] := Num(args[0],1); Apply(tmp); end
    else if fn = 'matrix3d' then
    begin
      Result := True;
      if Length(args) >= 16 then
      begin
        // CSS matrix3d is column-major; transpose into our row-major layout
        for i := 0 to 3 do
        begin
          tmp[0*4+i] := Num(args[i*4+0], 0); tmp[1*4+i] := Num(args[i*4+1], 0);
          tmp[2*4+i] := Num(args[i*4+2], 0); tmp[3*4+i] := Num(args[i*4+3], 0);
        end;
        Apply(tmp);
      end;
    end;
    // (2D matrix()/skew handled by the existing 2D path; ignored here)
  end;
  for i := 0 to 15 do M[i] := cur[i];
end;

class function TComputedStyle.ResolveBlock(const Block: string; const Base: TComputedStyle): TComputedStyle;
var d: TCSSDeclarations; p, key, val: string; ci: Integer;
begin
  Result := Base;
  d := TCSSDeclarations.Create;
  try
    for p in Block.Split([';']) do
    begin
      ci := Pos(':', p);
      if ci <= 0 then Continue;
      key := LowerCase(Trim(Copy(p, 1, ci - 1)));
      val := Trim(Copy(p, ci + 1, MaxInt));
      if (key <> '') and (val <> '') then d.AddOrSetValue(key, val);
    end;
    if d.Count > 0 then ApplyDeclarations(d, Result, Base);
  finally
    d.Free;
  end;
end;

{ Split a CSS value list on TOP-LEVEL commas only (commas inside rgba()/calc()
  parentheses are kept), for multi-value box-shadow / transition / etc. }
function SplitTopLevelComma(const s: string): TStringArray;
var i, depth, start: Integer;
begin
  SetLength(Result, 0); depth := 0; start := 1;
  for i := 1 to Length(s) do
  begin
    if s[i] = '(' then Inc(depth)
    else if s[i] = ')' then begin if depth > 0 then Dec(depth); end
    else if (s[i] = ',') and (depth = 0) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Trim(Copy(s, start, i - start));
      start := i + 1;
    end;
  end;
  SetLength(Result, Length(Result) + 1);
  Result[High(Result)] := Trim(Copy(s, start, Length(s) - start + 1));
end;

{ Parse one shadow spec: [inset] offX offY [blur [spread]] [color]. }
function ParseOneBoxShadow(const raw: string; FontSize: Single): TBoxShadow;
var s, t: string; parts: TStringArray; nums: array of Single; pl: Single;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Color := $40000000;   // default semi-transparent black
  Result.Active := True;
  s := raw.Trim.ToLower;
  Result.Inset := s.Contains('inset');
  s := s.Replace('inset', '').Trim;
  parts := s.Split([' ']);
  SetLength(nums, 0);
  for t in parts do
  begin
    if Trim(t) = '' then Continue;
    pl := TComputedStyle.ParseLength(Trim(t), FontSize);
    if (Trim(t).EndsWith('px')) or (Trim(t).EndsWith('em')) or (Trim(t).EndsWith('rem')) or
       (Trim(t) = '0') or (StrToFloatDef(Trim(t), Single.MaxValue) <> Single.MaxValue) then
    begin SetLength(nums, Length(nums) + 1); nums[High(nums)] := pl; end
    else
      Result.Color := TComputedStyle.ParseColor(Trim(t));
  end;
  if Length(nums) >= 1 then Result.OffsetX := nums[0];
  if Length(nums) >= 2 then Result.OffsetY := nums[1];
  if Length(nums) >= 3 then Result.BlurRadius := nums[2];
  if Length(nums) >= 4 then Result.SpreadRadius := nums[3];
end;

{ Substitute var(--name[, fallback]) in a value against Props (recursively). A
  standalone twin of TCSSStyleSheet.ResolveVarWith for the inline-style path. }
function ResolveVarStr(const Value: string; Props: TDictionary<string, string>): string;
var VarStart, VarEnd, CommaPos: Integer; VarExpr, VarName, Fallback, Resolved: string;
begin
  Result := Value;
  VarStart := Result.IndexOf('var(');
  while VarStart >= 0 do
  begin
    VarEnd := Result.IndexOf(')', VarStart + 4);
    if VarEnd < 0 then Break;
    VarExpr := Result.Substring(VarStart + 4, VarEnd - VarStart - 4).Trim;
    CommaPos := VarExpr.IndexOf(',');
    if CommaPos >= 0 then
    begin VarName := VarExpr.Substring(0, CommaPos).Trim; Fallback := VarExpr.Substring(CommaPos + 1).Trim; end
    else begin VarName := VarExpr; Fallback := ''; end;
    if Props.TryGetValue(VarName, Resolved) then
    begin
      if Resolved.Contains('var(') then Resolved := ResolveVarStr(Resolved, Props);
      Result := Result.Substring(0, VarStart) + Resolved + Result.Substring(VarEnd + 1);
    end
    else if Fallback <> '' then
      Result := Result.Substring(0, VarStart) + Fallback + Result.Substring(VarEnd + 1)
    else Break;
    VarStart := Result.IndexOf('var(');
  end;
end;

{ Accumulate one translate() argument into its px and % parts (CSS: a % in a
  translate is a fraction of the element's OWN size, resolved at paint time;
  everything else — px/em/rem/vw/vh/calc() — is a length). This keeps px and %
  separate so the engine can replicate the browser's translate(-50%,-50%) and
  compositions like translate(-50%,-50%) translate(12px,8px) exactly. }
procedure AccumTranslateArg(const RawArg: string; EmSize: Single; var PxAcc, PctAcc: Single);
var a: string;
begin
  a := RawArg.Trim;
  if a = '' then Exit;
  if a.EndsWith('%') then
    PctAcc := PctAcc + StrToFloatDef(Copy(a, 1, Length(a) - 1).Trim, 0)
  else
    PxAcc := PxAcc + TComputedStyle.ParseLength(a, EmSize);
end;

class procedure TComputedStyle.ApplyDeclarations(Decls: TCSSDeclarations; var Style: TComputedStyle; const ParentStyle: TComputedStyle; GlobalVars: TDictionary<string, string>);
var
  Temp: string;
  VarProps, ResolvedDecls: TDictionary<string, string>;
  DKV: TPair<string, string>;
  HadVar: Boolean;
  BgVal, ColorPart: string;
  UrlPos: Integer;
  BgRest: string;
  BgLayers: TArray<string>;
  i: Integer;
  LH: Single;
  BParts, RParts, OvParts, SParts, OParts, FlexParts, TsParts, BgParts, GArgs, InsetParts, TfArgs: TStringArray;
  BP, BT, SP, ST, OP, OT, TsP, TsT, GArg, OvPart: string;
  R0, Ra, Rb, Rc, PL: Single;
  RCorner: array of string; RI: Integer;   // border-radius per-corner source strings
  FParts: TStringArray;
  fi, slashp, fj, fTimeIdx: Integer;
  fLp, fSz, fLhs, fFam: string;
  av: Single;
  Nums: array of Single;
  ShadowStr, OutlineStr, FloatStr, ClrStr, FlexStr, TsStr: string;
  InsT, InsR, InsB, InsL: string;
  GradientSrc, GSrc, GLower, GInner, GAngleStr: string;
  GP1, GP2: Integer;
  GColors: array of TAlphaColor;
  TfStr, FnName, ArgStr, AStr: string;
  TfPos, NameStart, ArgStart, TfDepth: Integer;
  tdTok, tdLine: string;

  function ShouldSkip(const V: string): Boolean;
  var TV: string;
  begin
    TV := V.Trim;
    Result := TV.Contains('var(') or SameText(TV, 'inherit') or
      SameText(TV, 'initial') or SameText(TV, 'unset') or SameText(TV, 'revert');
  end;

begin
  // Inline var(): resolve var(--x) against the element's own custom properties
  // before applying (stylesheet/:root-scoped vars are already resolved upstream).
  // Covers `style="--c:red; background:var(--c)"`.
  HadVar := False;
  for DKV in Decls do
    if DKV.Value.Contains('var(') then begin HadVar := True; Break; end;
  if HadVar then
  begin
    VarProps := TDictionary<string, string>.Create;
    ResolvedDecls := TDictionary<string, string>.Create;
    try
      // global (:root / stylesheet) custom properties first, then the element's
      // own inline --props override them.
      if GlobalVars <> nil then
        for DKV in GlobalVars do VarProps.AddOrSetValue(DKV.Key, DKV.Value);
      for DKV in Decls do
        if DKV.Key.StartsWith('--') then VarProps.AddOrSetValue(DKV.Key, DKV.Value);
      for DKV in Decls do
        if DKV.Value.Contains('var(') then
          ResolvedDecls.AddOrSetValue(DKV.Key, ResolveVarStr(DKV.Value, VarProps));
      for DKV in ResolvedDecls do Decls.AddOrSetValue(DKV.Key, DKV.Value);   // mutate after iterating
    finally
      ResolvedDecls.Free; VarProps.Free;
    end;
  end;
  if Decls.TryGetValue('color', Temp) and not ShouldSkip(Temp) then
    Style.Color := ParseColor(Temp);
  if Decls.TryGetValue('background-color', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'currentcolor') then Style.BackgroundColor := Style.Color
    else Style.BackgroundColor := ParseColor(Temp);
    Style.BackgroundExplicit := True;   // author set it — controls keep it (even transparent)
  end;
  if Decls.TryGetValue('background', Temp) and not ShouldSkip(Temp) then
  begin
    Style.BackgroundExplicit := True;
    BgVal := Temp.Trim;
    // Extract url(...) if present
    if BgVal.ToLower.Contains('url(') then
    begin
      ExtractBgImageUrl(BgVal, Style.BackgroundImage);
      // Try to parse a color from the portion before url()
      UrlPos := BgVal.ToLower.IndexOf('url(');
      if UrlPos > 0 then
      begin
        ColorPart := BgVal.Substring(0, UrlPos).Trim;
        if ColorPart <> '' then
          Style.BackgroundColor := ParseColor(ColorPart);
      end;
      // position / size / repeat from the shorthand — strip url(...) first so
      // its path '/' doesn't split the size (e.g. `url(x) center/cover no-repeat`)
      BgRest := BgVal;
      UrlPos := BgRest.ToLower.IndexOf('url(');
      if UrlPos >= 0 then
      begin
        i := BgRest.IndexOf(')', UrlPos);
        if i > UrlPos then BgRest := BgRest.Remove(UrlPos, i - UrlPos + 1);
      end;
      ApplyBgShorthandParts(BgRest, Style.FontSize, Style);
    end
    else if BgVal.ToLower.Contains('gradient(') then
    begin
      // a `<gradient>, <colour>` layer list: the trailing solid colour is the
      // background-color (bottom layer); the gradient (parsed below) paints on
      // top. Split at top level so the gradient's own commas don't interfere.
      BgLayers := SplitTopLevelCommas(BgVal);
      if Length(BgLayers) >= 2 then
      begin
        BgRest := BgLayers[High(BgLayers)].Trim;
        if (not BgRest.ToLower.Contains('gradient(')) and (not BgRest.ToLower.Contains('url(')) then
          Style.BackgroundColor := ParseColor(BgRest);
      end;
    end
    else if SameText(Trim(BgVal), 'currentcolor') then
      Style.BackgroundColor := Style.Color   // `background:currentColor` → the text colour
    else
      // a plain solid colour
      Style.BackgroundColor := ParseColor(BgVal);
  end;
  if Decls.TryGetValue('font-family', Temp) and not ShouldSkip(Temp) then
    Style.FontFamily := Temp.DeQuotedString('''').DeQuotedString('"');
  if Decls.TryGetValue('font-size', Temp) and not ShouldSkip(Temp) then
  begin
    Temp := Temp.Trim;
    if Temp.EndsWith('%') then
      // font-size:% resolves against the PARENT font-size (ParseLength would
      // return a negative percentage marker that corrupts layout)
      Style.FontSize := ParentStyle.FontSize *
        StrToFloatDef(Copy(Temp, 1, Length(Temp) - 1), 100) / 100
    else
      Style.FontSize := ParseLength(Temp, ParentStyle.FontSize);
  end;
  if Decls.TryGetValue('font-weight', Temp) and not ShouldSkip(Temp) then
  begin
    Temp := Temp.Trim.ToLower;
    if Temp = 'normal' then Style.FontWeight := 400
    else if Temp = 'bold' then Style.FontWeight := 700
    else if Temp = 'bolder' then Style.FontWeight := 700
    else if Temp = 'lighter' then Style.FontWeight := 300
    else if Temp = 'light' then Style.FontWeight := 300
    else if Temp = 'medium' then Style.FontWeight := 500
    else if Temp = 'semibold' then Style.FontWeight := 600
    else if Temp = 'black' then Style.FontWeight := 900
    else Style.FontWeight := StrToIntDef(Temp, 400);
    Style.Bold := Style.FontWeight >= 600;   // legacy flag
  end;
  if Decls.TryGetValue('font-style', Temp) and not ShouldSkip(Temp) then
    Style.Italic := SameText(Temp, 'italic') or SameText(Temp, 'oblique');
  if Decls.TryGetValue('text-decoration', Temp) and not ShouldSkip(Temp) then
  begin
    // shorthand: line(s) + style + color in any order, e.g. "underline wavy #f5a"
    tdLine := '';
    for tdTok in Temp.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty) do
    begin
      if (tdTok = 'none') or (tdTok = 'underline') or (tdTok = 'overline') or
         (tdTok = 'line-through') or (tdTok = 'blink') then
      begin
        if tdLine = '' then tdLine := tdTok else tdLine := tdLine + ' ' + tdTok;
      end
      else if (tdTok = 'solid') or (tdTok = 'double') or (tdTok = 'dotted') or
              (tdTok = 'dashed') or (tdTok = 'wavy') then
        Style.TextDecorationStyle := tdTok
      else
        Style.TextDecorationColor := ParseColor(tdTok);   // color token
    end;
    if tdLine <> '' then Style.TextDecoration := tdLine;
  end;
  if Decls.TryGetValue('text-decoration-line', Temp) and not ShouldSkip(Temp) then
    Style.TextDecoration := Temp.ToLower;
  if Decls.TryGetValue('text-decoration-style', Temp) and not ShouldSkip(Temp) then
    Style.TextDecorationStyle := Temp.ToLower;
  if Decls.TryGetValue('text-decoration-color', Temp) and not ShouldSkip(Temp) then
    Style.TextDecorationColor := ParseColor(Temp);
  if Decls.TryGetValue('text-decoration-thickness', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'auto') or SameText(Trim(Temp), 'from-font') then Style.UnderThickness := 0
    else Style.UnderThickness := ParseLength(Temp, Style.FontSize);
  end;
  if Decls.TryGetValue('text-underline-offset', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'auto') then Style.UnderOffset := 0
    else Style.UnderOffset := ParseLength(Temp, Style.FontSize);
  end;
  // text-emphasis shorthand: fill/shape keywords ‖ a <string> ‖ a <color>, any
  // order. Shape/fill keywords (and a quoted custom mark) go to TextEmphasisStyle
  // (resolved to a glyph at paint); anything else is treated as the colour.
  if (Decls.TryGetValue('text-emphasis', Temp) or Decls.TryGetValue('-webkit-text-emphasis', Temp))
     and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.TextEmphasisStyle := ''
    else
    begin
      tdLine := '';
      for tdTok in Temp.Split([' '], TStringSplitOptions.ExcludeEmpty) do
      begin
        if (LowerCase(tdTok) = 'filled') or (LowerCase(tdTok) = 'open') or
           (LowerCase(tdTok) = 'dot') or (LowerCase(tdTok) = 'circle') or
           (LowerCase(tdTok) = 'double-circle') or (LowerCase(tdTok) = 'triangle') or
           (LowerCase(tdTok) = 'sesame') or (Pos('"', tdTok) > 0) or (Pos('''', tdTok) > 0) then
        begin
          if tdLine = '' then tdLine := tdTok else tdLine := tdLine + ' ' + tdTok;
        end
        else
          Style.TextEmphasisColor := ParseColor(tdTok);
      end;
      if tdLine <> '' then Style.TextEmphasisStyle := tdLine;
    end;
  end;
  if (Decls.TryGetValue('text-emphasis-style', Temp) or Decls.TryGetValue('-webkit-text-emphasis-style', Temp))
     and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.TextEmphasisStyle := ''
    else Style.TextEmphasisStyle := Trim(Temp);
  end;
  if (Decls.TryGetValue('text-emphasis-color', Temp) or Decls.TryGetValue('-webkit-text-emphasis-color', Temp))
     and not ShouldSkip(Temp) then
    Style.TextEmphasisColor := ParseColor(Trim(Temp));
  if (Decls.TryGetValue('text-emphasis-position', Temp) or Decls.TryGetValue('-webkit-text-emphasis-position', Temp))
     and not ShouldSkip(Temp) then
    Style.TextEmphasisOver := Pos('under', LowerCase(Temp)) = 0;
  if (Decls.TryGetValue('background-clip', Temp) or
      Decls.TryGetValue('-webkit-background-clip', Temp)) and not ShouldSkip(Temp) then
    Style.BackgroundClipText := SameText(Trim(Temp), 'text');
  if Decls.TryGetValue('writing-mode', Temp) and not ShouldSkip(Temp) then
    Style.WritingMode := Temp.ToLower;
  if Decls.TryGetValue('text-orientation', Temp) and not ShouldSkip(Temp) then
    Style.TextOrientation := Temp.ToLower;
  if Decls.TryGetValue('text-align', Temp) and not ShouldSkip(Temp) then
  begin
    Temp := Temp.ToLower;
    if Temp = 'center' then Style.TextAlign := TTextAlign.Center
    else if Temp = 'right' then Style.TextAlign := TTextAlign.Trailing
    else if Temp = 'justify' then Style.TextAlign := TTextAlign.Leading
    else Style.TextAlign := TTextAlign.Leading;
    Style.TextJustify := (Temp = 'justify');
    Style.TextAlignSet := (Temp <> 'start');   // explicit alignment (not the initial 'start')
  end;
  if Decls.TryGetValue('direction', Temp) and not ShouldSkip(Temp) then
    Style.Direction := Temp.Trim.ToLower;
  if Decls.TryGetValue('text-align-last', Temp) and not ShouldSkip(Temp) then
    Style.TextAlignLast := Temp.Trim.ToLower;
  // text-justify: only 'none' has a visible effect for us — it turns OFF the
  // justification that text-align:justify enabled. inter-word/auto keep it on.
  if Decls.TryGetValue('text-justify', Temp) and not ShouldSkip(Temp) then
    if SameText(Trim(Temp), 'none') then Style.TextJustify := False;
  if (Decls.TryGetValue('tab-size', Temp) or Decls.TryGetValue('-moz-tab-size', Temp))
     and not ShouldSkip(Temp) then
    Style.TabSize := Max(0, StrToIntDef(Trim(StringReplace(Temp, 'px', '', [rfIgnoreCase])), 8));
  if Decls.TryGetValue('line-height', Temp) and not ShouldSkip(Temp) then
  begin
    // LineHeight is stored as a unitless multiple of the element's font-size.
    Temp := Temp.Trim.ToLower;
    if Temp.EndsWith('%') then
    begin
      // 150% -> 1.5x the font-size.
      LH := StrToFloatDef(Temp.Replace('%', ''), 0);
      if LH > 0 then Style.LineHeight := LH / 100;
    end
    else if Temp.EndsWith('rem') then
    begin
      // rem = root font-size (16px base, as ParseLength assumes).
      LH := StrToFloatDef(Temp.Replace('rem', ''), 0);
      if (LH > 0) and (Style.FontSize > 0) then
        Style.LineHeight := (LH * 16) / Style.FontSize;
    end
    else
    begin
      // px -> divide out font-size; unitless or em -> already the multiple.
      LH := StrToFloatDef(Temp.Replace('px', '').Replace('em', ''), 0);
      if LH > 0 then
      begin
        if Temp.Contains('px') then
          Style.LineHeight := LH / Style.FontSize
        else
          Style.LineHeight := LH;
      end;
    end;
  end;
  if Decls.TryGetValue('caption-side', Temp) and not ShouldSkip(Temp) then
    Style.CaptionSide := Temp.Trim.ToLower;
  if Decls.TryGetValue('table-layout', Temp) and not ShouldSkip(Temp) then
    Style.TableLayout := Temp.Trim.ToLower;
  if Decls.TryGetValue('empty-cells', Temp) and not ShouldSkip(Temp) then
    Style.EmptyCells := Temp.Trim.ToLower;
  if Decls.TryGetValue('margin', Temp) and not ShouldSkip(Temp) then
    ParseEdgeShorthand(Temp, Style.Margin, Style.FontSize);
  if Decls.TryGetValue('margin-top', Temp) and not ShouldSkip(Temp) then
    Style.Margin.Top := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('margin-right', Temp) and not ShouldSkip(Temp) then
    Style.Margin.Right := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('margin-bottom', Temp) and not ShouldSkip(Temp) then
    Style.Margin.Bottom := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('margin-left', Temp) and not ShouldSkip(Temp) then
    Style.Margin.Left := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('padding', Temp) and not ShouldSkip(Temp) then
    ParseEdgeShorthand(Temp, Style.Padding, Style.FontSize);
  if Decls.TryGetValue('padding-top', Temp) and not ShouldSkip(Temp) then
    Style.Padding.Top := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('padding-right', Temp) and not ShouldSkip(Temp) then
    Style.Padding.Right := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('padding-bottom', Temp) and not ShouldSkip(Temp) then
    Style.Padding.Bottom := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('padding-left', Temp) and not ShouldSkip(Temp) then
    Style.Padding.Left := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('border', Temp) and not ShouldSkip(Temp) then
  begin
    BParts := Temp.Split([' ']);
    for BP in BParts do
    begin
      BT := BP.Trim.ToLower;
      if BT = 'none' then
        Style.BorderWidths.Clear
      else if (BT.EndsWith('px')) or (StrToFloatDef(BT, -1) >= 0) then
        Style.SetBorderWidth(StrToFloatDef(BT.Replace('px', ''), 1))
      else if (BT = 'solid') or (BT = 'dashed') or (BT = 'dotted') or
              (BT = 'double') or (BT = 'groove') or (BT = 'ridge') or
              (BT = 'inset') or (BT = 'outset') then
        Style.BorderStyle := BT   // dashed/dotted/double rendered; others → solid
      else
        Style.SetBorderColor(ParseColor(BT));
    end;
  end;
  if Decls.TryGetValue('border-style', Temp) and not ShouldSkip(Temp) then
    Style.BorderStyle := Temp.Trim.ToLower;
  // Per-side border shorthands: border-top, border-right, border-bottom, border-left
  if Decls.TryGetValue('border-top', Temp) and not ShouldSkip(Temp) then
  begin
    BParts := Temp.Split([' ']);
    for BP in BParts do
    begin
      BT := BP.Trim.ToLower;
      if BT = 'none' then
        Style.BorderWidths.Top := 0
      else if (BT.EndsWith('px')) or (StrToFloatDef(BT, -1) >= 0) then
        Style.BorderWidths.Top := StrToFloatDef(BT.Replace('px', ''), 1)
      else if (BT = 'solid') or (BT = 'dashed') or (BT = 'dotted') or
              (BT = 'double') or (BT = 'groove') or (BT = 'ridge') or
              (BT = 'inset') or (BT = 'outset') then
        Style.BorderStyle := BT
      else
        Style.BorderColors[0] := ParseColor(BT);
    end;
  end;
  if Decls.TryGetValue('border-right', Temp) and not ShouldSkip(Temp) then
  begin
    BParts := Temp.Split([' ']);
    for BP in BParts do
    begin
      BT := BP.Trim.ToLower;
      if BT = 'none' then
        Style.BorderWidths.Right := 0
      else if (BT.EndsWith('px')) or (StrToFloatDef(BT, -1) >= 0) then
        Style.BorderWidths.Right := StrToFloatDef(BT.Replace('px', ''), 1)
      else if (BT = 'solid') or (BT = 'dashed') or (BT = 'dotted') or
              (BT = 'double') or (BT = 'groove') or (BT = 'ridge') or
              (BT = 'inset') or (BT = 'outset') then
        Style.BorderStyle := BT
      else
        Style.BorderColors[1] := ParseColor(BT);
    end;
  end;
  if Decls.TryGetValue('border-bottom', Temp) and not ShouldSkip(Temp) then
  begin
    BParts := Temp.Split([' ']);
    for BP in BParts do
    begin
      BT := BP.Trim.ToLower;
      if BT = 'none' then
        Style.BorderWidths.Bottom := 0
      else if (BT.EndsWith('px')) or (StrToFloatDef(BT, -1) >= 0) then
        Style.BorderWidths.Bottom := StrToFloatDef(BT.Replace('px', ''), 1)
      else if (BT = 'solid') or (BT = 'dashed') or (BT = 'dotted') or
              (BT = 'double') or (BT = 'groove') or (BT = 'ridge') or
              (BT = 'inset') or (BT = 'outset') then
        Style.BorderStyle := BT
      else
        Style.BorderColors[2] := ParseColor(BT);
    end;
  end;
  if Decls.TryGetValue('border-left', Temp) and not ShouldSkip(Temp) then
  begin
    BParts := Temp.Split([' ']);
    for BP in BParts do
    begin
      BT := BP.Trim.ToLower;
      if BT = 'none' then
        Style.BorderWidths.Left := 0
      else if (BT.EndsWith('px')) or (StrToFloatDef(BT, -1) >= 0) then
        Style.BorderWidths.Left := StrToFloatDef(BT.Replace('px', ''), 1)
      else if (BT = 'solid') or (BT = 'dashed') or (BT = 'dotted') or
              (BT = 'double') or (BT = 'groove') or (BT = 'ridge') or
              (BT = 'inset') or (BT = 'outset') then
        Style.BorderStyle := BT
      else
        Style.BorderColors[3] := ParseColor(BT);
    end;
  end;
  if Decls.TryGetValue('border-color', Temp) and not ShouldSkip(Temp) then
    Style.SetBorderColor(ParseColor(Temp));
  if Decls.TryGetValue('border-width', Temp) and not ShouldSkip(Temp) then
    Style.SetBorderWidth(ParseLength(Temp, Style.FontSize));
  if Decls.TryGetValue('border-radius', Temp) and not ShouldSkip(Temp) then
  begin
    RParts := Temp.Trim.Split([' '], TStringSplitOptions.ExcludeEmpty);
    // Map the 1/2/3/4-value shorthand to a source string per corner (TL,TR,BR,BL),
    // then parse each — recording whether it was a % (resolved against the box at
    // paint) and storing a % as its positive magnitude (a raw negative still means
    // "inherit"). ParseLength returns -pct for a percentage.
    SetLength(RCorner, 4);
    case Length(RParts) of
      1: begin RCorner[0]:=RParts[0]; RCorner[1]:=RParts[0]; RCorner[2]:=RParts[0]; RCorner[3]:=RParts[0]; end;
      2: begin RCorner[0]:=RParts[0]; RCorner[2]:=RParts[0]; RCorner[1]:=RParts[1]; RCorner[3]:=RParts[1]; end;
      3: begin RCorner[0]:=RParts[0]; RCorner[1]:=RParts[1]; RCorner[3]:=RParts[1]; RCorner[2]:=RParts[2]; end;
    else
      if Length(RParts) >= 4 then
      begin RCorner[0]:=RParts[0]; RCorner[1]:=RParts[1]; RCorner[2]:=RParts[2]; RCorner[3]:=RParts[3]; end
      else begin RCorner[0]:='0'; RCorner[1]:='0'; RCorner[2]:='0'; RCorner[3]:='0'; end;
    end;
    for RI := 0 to 3 do
    begin
      Style.BorderRadiiPct[RI] := RCorner[RI].Trim.EndsWith('%');
      R0 := ParseLength(RCorner[RI], Style.FontSize);
      if Style.BorderRadiiPct[RI] then R0 := Abs(R0);   // % → positive magnitude
      Style.BorderRadii[RI] := R0;
    end;
    Style.BorderRadius := Style.BorderRadii[0];
  end;
  if Decls.TryGetValue('border-top-left-radius', Temp) and not ShouldSkip(Temp) then
    Style.BorderRadii[0] := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('border-top-right-radius', Temp) and not ShouldSkip(Temp) then
    Style.BorderRadii[1] := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('border-bottom-right-radius', Temp) and not ShouldSkip(Temp) then
    Style.BorderRadii[2] := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('border-bottom-left-radius', Temp) and not ShouldSkip(Temp) then
    Style.BorderRadii[3] := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('width', Temp) and not ShouldSkip(Temp) then
    Style.ExplicitWidth := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('height', Temp) and not ShouldSkip(Temp) then
    Style.ExplicitHeight := ParseLength(Temp, Style.FontSize);
  // aspect-ratio: <w> [/ <h>]  — a single number is w/1
  if Decls.TryGetValue('aspect-ratio', Temp) and not ShouldSkip(Temp) then
    Style.AspectRatio := ParseAspectRatio(Temp);
  if Decls.TryGetValue('display', Temp) and not ShouldSkip(Temp) then
    Style.Display := Temp.Trim.ToLower;  // Trim: 'display: inline-block' → no leading space
  if Decls.TryGetValue('vertical-align', Temp) and not ShouldSkip(Temp) then
    Style.VerticalAlign := Temp.ToLower;
  if Decls.TryGetValue('white-space', Temp) and not ShouldSkip(Temp) then
    Style.WhiteSpace := Temp.Trim.ToLower;
  if Decls.TryGetValue('text-wrap', Temp) and not ShouldSkip(Temp) then
    Style.TextWrap := Temp.Trim.ToLower;
  if Decls.TryGetValue('text-wrap-mode', Temp) and not ShouldSkip(Temp) then
    Style.TextWrap := Temp.Trim.ToLower;
  if Decls.TryGetValue('box-sizing', Temp) and not ShouldSkip(Temp) then
    Style.BoxSizing := Temp.ToLower;
  if (Decls.TryGetValue('appearance', Temp) or Decls.TryGetValue('-webkit-appearance', Temp))
     and not ShouldSkip(Temp) then
    Style.AppearanceNone := SameText(Temp.Trim, 'none');
  if Decls.TryGetValue('cursor', Temp) and not ShouldSkip(Temp) then
    Style.CSSCursor := Temp.ToLower;
  if Decls.TryGetValue('accent-color', Temp) and not ShouldSkip(Temp) then
    Style.AccentColor := ParseColor(Temp);
  if Decls.TryGetValue('caret-color', Temp) and not ShouldSkip(Temp) then
    Style.CaretColor := ParseColor(Temp);
  if Decls.TryGetValue('pointer-events', Temp) and not ShouldSkip(Temp) then
    Style.PointerEventsNone := SameText(Trim(Temp), 'none');
  if Decls.TryGetValue('border-collapse', Temp) and not ShouldSkip(Temp) then
    Style.BorderCollapse := SameText(Trim(Temp), 'collapse');
  if Decls.TryGetValue('border-spacing', Temp) and not ShouldSkip(Temp) then
    Style.BorderSpacing := ParseLength(Trim(Temp).Split([' '])[0], Style.FontSize);

  if Decls.TryGetValue('object-fit', Temp) and not ShouldSkip(Temp) then
    Style.ObjectFit := Temp.Trim.ToLower;
  if Decls.TryGetValue('object-position', Temp) and not ShouldSkip(Temp) then
    Style.ObjectPosition := Temp.Trim.ToLower;
  if Decls.TryGetValue('background-image', Temp) and not ShouldSkip(Temp) then
    ExtractBgImageUrl(Temp, Style.BackgroundImage);
  if Decls.TryGetValue('background-size', Temp) and not ShouldSkip(Temp) then
    Style.BackgroundSize := Temp.Trim.ToLower;

  if Decls.TryGetValue('position', Temp) and not ShouldSkip(Temp) then
    Style.CSSPosition := Temp.Trim.ToLower;
  if Decls.TryGetValue('z-index', Temp) and not ShouldSkip(Temp) then
    Style.ZIndex := StrToIntDef(Trim(Temp), 0);
  if Decls.TryGetValue('top', Temp) and not ShouldSkip(Temp) then
    Style.CSSTop := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('left', Temp) and not ShouldSkip(Temp) then
    Style.CSSLeft := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('right', Temp) and not ShouldSkip(Temp) then
    Style.CSSRight := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('bottom', Temp) and not ShouldSkip(Temp) then
    Style.CSSBottom := ParseLength(Temp, Style.FontSize);

  // CSS `inset` shorthand for top/right/bottom/left. Same 1-2-3-4 value
  // pattern as `margin` / `padding`. Only fills sides the longhand block
  // didn't already set, so an explicit `top: 10px` after `inset: 0`
  // keeps the 10px.
  if Decls.TryGetValue('inset', Temp) and not ShouldSkip(Temp) then
  begin
    InsetParts := Temp.Trim.Split([' '], TStringSplitOptions.ExcludeEmpty);
    case Length(InsetParts) of
      1: begin InsT := InsetParts[0]; InsR := InsetParts[0]; InsB := InsetParts[0]; InsL := InsetParts[0]; end;
      2: begin InsT := InsetParts[0]; InsB := InsetParts[0]; InsR := InsetParts[1]; InsL := InsetParts[1]; end;
      3: begin InsT := InsetParts[0]; InsR := InsetParts[1]; InsL := InsetParts[1]; InsB := InsetParts[2]; end;
    else
      InsT := InsetParts[0]; InsR := InsetParts[1]; InsB := InsetParts[2]; InsL := InsetParts[3];
    end;
    if Style.CSSTop    <= -9990 then Style.CSSTop    := ParseLength(InsT, Style.FontSize);
    if Style.CSSRight  <= -9990 then Style.CSSRight  := ParseLength(InsR, Style.FontSize);
    if Style.CSSBottom <= -9990 then Style.CSSBottom := ParseLength(InsB, Style.FontSize);
    if Style.CSSLeft   <= -9990 then Style.CSSLeft   := ParseLength(InsL, Style.FontSize);
  end;

  if Decls.TryGetValue('text-transform', Temp) and not ShouldSkip(Temp) then
    Style.TextTransform := Temp.ToLower;
  if Decls.TryGetValue('font-variant', Temp) and not ShouldSkip(Temp) then
    Style.SmallCaps := Pos('small-caps', Temp.ToLower) > 0;
  if Decls.TryGetValue('font-stretch', Temp) and not ShouldSkip(Temp) then
    Style.FontStretch := ParseFontStretch(Temp);

  if Decls.TryGetValue('opacity', Temp) and not ShouldSkip(Temp) then
    Style.Opacity := Max(0, Min(1, StrToFloatDef(Temp, 1.0)));

  if Decls.TryGetValue('min-width', Temp) and not ShouldSkip(Temp) then
    Style.MinWidth := ParseLength(Temp, Style.FontSize);
  // max-width/max-height: none = no limit (-1), not ParseLength's 0
  if Decls.TryGetValue('max-width', Temp) and not ShouldSkip(Temp) then
    if SameText(Trim(Temp), 'none') then Style.MaxWidth := -1
    else Style.MaxWidth := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('min-height', Temp) and not ShouldSkip(Temp) then
    Style.MinHeight := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('max-height', Temp) and not ShouldSkip(Temp) then
    if SameText(Trim(Temp), 'none') then Style.MaxHeight := -1
    else Style.MaxHeight := ParseLength(Temp, Style.FontSize);

  if Decls.TryGetValue('letter-spacing', Temp) and not ShouldSkip(Temp) then
    Style.LetterSpacing := ParseLength(Temp, Style.FontSize);

  if Decls.TryGetValue('word-spacing', Temp) and not ShouldSkip(Temp) then
    Style.WordSpacing := ParseLength(Temp, Style.FontSize);

  // animation shorthand: name duration timing delay iteration-count direction
  if Decls.TryGetValue('animation', Temp) and not ShouldSkip(Temp) then
  begin
    fTimeIdx := 0;
    for fLp in Temp.Trim.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty) do
    begin
      if fLp.EndsWith('ms') then
      begin
        av := StrToFloatDef(Copy(fLp, 1, Length(fLp) - 2), 0) / 1000;
        if fTimeIdx = 0 then Style.AnimDuration := av else Style.AnimDelay := av;
        Inc(fTimeIdx);
      end
      else if fLp.EndsWith('s') and (StrToFloatDef(Copy(fLp, 1, Length(fLp) - 1), -9e9) > -9e9) then
      begin
        av := StrToFloatDef(Copy(fLp, 1, Length(fLp) - 1), 0);
        if fTimeIdx = 0 then Style.AnimDuration := av else Style.AnimDelay := av;
        Inc(fTimeIdx);
      end
      else if fLp = 'infinite' then Style.AnimIterCount := -1
      else if (fLp = 'linear') or fLp.StartsWith('ease') or fLp.StartsWith('cubic-')
              or fLp.StartsWith('steps') then Style.AnimTiming := fLp
      else if (fLp = 'normal') or (fLp = 'reverse') or (fLp = 'alternate')
              or (fLp = 'alternate-reverse') then Style.AnimDirection := fLp
      else if (fLp = 'forwards') or (fLp = 'backwards') or (fLp = 'both')
              or (fLp = 'running') or (fLp = 'paused') then
        Continue  // animation-fill-mode / play-state: recognised so it isn't taken as the name
      else if fLp = 'none' then Style.AnimName := ''
      else if StrToFloatDef(fLp, -9e9) > -9e9 then Style.AnimIterCount := StrToFloatDef(fLp, 1)
      else Style.AnimName := fLp;
    end;
  end;
  if Decls.TryGetValue('animation-name', Temp) and not ShouldSkip(Temp) then
    if SameText(Trim(Temp), 'none') then Style.AnimName := '' else Style.AnimName := Trim(Temp).ToLower;
  if Decls.TryGetValue('animation-duration', Temp) and not ShouldSkip(Temp) then
  begin
    Temp := Trim(Temp).ToLower;
    if Temp.EndsWith('ms') then Style.AnimDuration := StrToFloatDef(Copy(Temp, 1, Length(Temp) - 2), 0) / 1000
    else Style.AnimDuration := StrToFloatDef(Copy(Temp, 1, Length(Temp) - 1), 0);
  end;
  if Decls.TryGetValue('animation-delay', Temp) and not ShouldSkip(Temp) then
  begin
    Temp := Trim(Temp).ToLower;
    if Temp.EndsWith('ms') then Style.AnimDelay := StrToFloatDef(Copy(Temp, 1, Length(Temp) - 2), 0) / 1000
    else Style.AnimDelay := StrToFloatDef(Copy(Temp, 1, Length(Temp) - 1), 0);
  end;
  if Decls.TryGetValue('animation-timing-function', Temp) and not ShouldSkip(Temp) then
    Style.AnimTiming := Trim(Temp).ToLower;
  if Decls.TryGetValue('animation-iteration-count', Temp) and not ShouldSkip(Temp) then
    if SameText(Trim(Temp), 'infinite') then Style.AnimIterCount := -1
    else Style.AnimIterCount := StrToFloatDef(Trim(Temp), 1);
  if Decls.TryGetValue('animation-direction', Temp) and not ShouldSkip(Temp) then
    Style.AnimDirection := Trim(Temp).ToLower;

  // transition shorthand: [property] duration [timing] [delay]  (first comma group)
  if Decls.TryGetValue('transition', Temp) and not ShouldSkip(Temp) then
  begin
    Temp := Trim(Temp.ToLower);
    fi := Pos(',', Temp); if fi > 0 then Temp := Trim(Copy(Temp, 1, fi - 1));  // first group
    fTimeIdx := 0; Style.TransitionProp := 'all';
    for fLp in Temp.Split([' '], TStringSplitOptions.ExcludeEmpty) do
    begin
      if fLp.EndsWith('ms') then
      begin
        av := StrToFloatDef(Copy(fLp, 1, Length(fLp) - 2), 0) / 1000;
        if fTimeIdx = 0 then Style.TransitionDuration := av else Style.TransitionDelay := av; Inc(fTimeIdx);
      end
      else if fLp.EndsWith('s') and (StrToFloatDef(Copy(fLp, 1, Length(fLp) - 1), -9e9) > -9e9) then
      begin
        av := StrToFloatDef(Copy(fLp, 1, Length(fLp) - 1), 0);
        if fTimeIdx = 0 then Style.TransitionDuration := av else Style.TransitionDelay := av; Inc(fTimeIdx);
      end
      else if (fLp = 'linear') or fLp.StartsWith('ease') or fLp.StartsWith('cubic-') or fLp.StartsWith('steps') then
        Style.TransitionTiming := fLp
      else Style.TransitionProp := fLp;   // property name (or 'all'/'none')
    end;
  end;
  if Decls.TryGetValue('transition-property', Temp) and not ShouldSkip(Temp) then
    Style.TransitionProp := Trim(Temp).ToLower;
  if Decls.TryGetValue('transition-duration', Temp) and not ShouldSkip(Temp) then
  begin
    Temp := Trim(Temp).ToLower;
    if Temp.EndsWith('ms') then Style.TransitionDuration := StrToFloatDef(Copy(Temp, 1, Length(Temp) - 2), 0) / 1000
    else Style.TransitionDuration := StrToFloatDef(Copy(Temp, 1, Length(Temp) - 1), 0);
  end;
  if Decls.TryGetValue('transition-timing-function', Temp) and not ShouldSkip(Temp) then
    Style.TransitionTiming := Trim(Temp).ToLower;
  if Decls.TryGetValue('transition-delay', Temp) and not ShouldSkip(Temp) then
  begin
    Temp := Trim(Temp).ToLower;
    if Temp.EndsWith('ms') then Style.TransitionDelay := StrToFloatDef(Copy(Temp, 1, Length(Temp) - 2), 0) / 1000
    else Style.TransitionDelay := StrToFloatDef(Copy(Temp, 1, Length(Temp) - 1), 0);
  end;

  // font shorthand: [style] [variant] [weight] size[/line-height] family
  if Decls.TryGetValue('font', Temp) and not ShouldSkip(Temp) then
  begin
    FParts := Temp.Trim.Split([' '], TStringSplitOptions.ExcludeEmpty);
    fi := 0;
    while fi <= High(FParts) do   // leading style/variant/weight tokens
    begin
      fLp := LowerCase(FParts[fi]);
      if (fLp = 'italic') or (fLp = 'oblique') then Style.Italic := True
      else if fLp = 'bold' then begin Style.Bold := True; Style.FontWeight := 700; end
      else if fLp = 'small-caps' then Style.SmallCaps := True
      else if fLp = 'normal' then  // ignored
      else if (Length(fLp) = 3) and (StrToIntDef(fLp, 0) >= 100) then
        Style.FontWeight := StrToIntDef(fLp, 400)
      else Break;   // first non-keyword token = the size
      Inc(fi);
    end;
    if fi <= High(FParts) then
    begin
      fSz := FParts[fi];
      slashp := Pos('/', fSz);
      if slashp > 0 then
      begin
        Style.FontSize := ParseLength(Copy(fSz, 1, slashp - 1), Style.FontSize);
        fLhs := Copy(fSz, slashp + 1, MaxInt);
        if (Pos('px', fLhs) > 0) or (Pos('em', fLhs) > 0) then
          Style.LineHeight := ParseLength(fLhs, Style.FontSize)
        else Style.LineHeight := StrToFloatDef(fLhs, 1.4);
      end
      else
        Style.FontSize := ParseLength(fSz, Style.FontSize);
      Inc(fi);
      if fi <= High(FParts) then
      begin
        fFam := '';
        for fj := fi to High(FParts) do fFam := fFam + FParts[fj] + ' ';
        Style.FontFamily := Trim(fFam);
      end;
    end;
  end;

  if Decls.TryGetValue('text-indent', Temp) and not ShouldSkip(Temp) then
    Style.TextIndent := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('quotes', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') or SameText(Trim(Temp), 'auto') then Style.Quotes := Trim(Temp)
    else Style.Quotes := Temp.Trim;   // raw pairs, parsed at <q> layout time
  end;

  if Decls.TryGetValue('visibility', Temp) and not ShouldSkip(Temp) then
    Style.Visibility := Temp.ToLower;

  if Decls.TryGetValue('list-style-type', Temp) and not ShouldSkip(Temp) then
    Style.ListStyleType := Temp.ToLower;
  if Decls.TryGetValue('list-style-position', Temp) and not ShouldSkip(Temp) then
    Style.ListStyleInside := SameText(Trim(Temp), 'inside');
  if Decls.TryGetValue('list-style-image', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.ListStyleImage := ''
    else Style.ListStyleImage := ExtractFontSrcUrl(Temp);
  end;
  // list-style shorthand: <type> || <position> || <image>. A `position`
  // token (inside/outside) sets position; any other keyword sets the type.
  if Decls.TryGetValue('list-style', Temp) and not ShouldSkip(Temp) then
  begin
    // capture an image marker from the raw value (preserve URL case)
    if Pos('url(', LowerCase(Temp)) > 0 then Style.ListStyleImage := ExtractFontSrcUrl(Temp);
    for OvPart in Temp.Trim.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty) do
    begin
      if (OvPart = 'inside') or (OvPart = 'outside') then
        Style.ListStyleInside := (OvPart = 'inside')
      else if OvPart = 'none' then
      begin
        // `list-style: none` suppresses the marker (both type and image)
        Style.ListStyleType := 'none';
        Style.ListStyleImage := '';
      end
      else if OvPart.StartsWith('url(') then
        // image handled above (ExtractFontSrcUrl)
      else
        Style.ListStyleType := OvPart;
    end;
  end;

  if Decls.TryGetValue('resize', Temp) and not ShouldSkip(Temp) then
    Style.Resize := LowerCase(Trim(Temp));
  if (Decls.TryGetValue('user-select', Temp) or Decls.TryGetValue('-webkit-user-select', Temp))
     and not ShouldSkip(Temp) then
    Style.UserSelect := LowerCase(Trim(Temp));
  if Decls.TryGetValue('overflow', Temp) and not ShouldSkip(Temp) then
  begin
    // overflow shorthand: `overflow: <x> <y>` or `overflow: <both>`
    OvParts := Temp.Trim.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty);
    if Length(OvParts) >= 2 then
    begin
      Style.OverflowX := OvParts[0];
      Style.OverflowY := OvParts[1];
      Style.Overflow := OvParts[0];
    end
    else if Length(OvParts) = 1 then
    begin
      Style.Overflow := OvParts[0];
      Style.OverflowX := OvParts[0];
      Style.OverflowY := OvParts[0];
    end;
  end;
  if Decls.TryGetValue('overflow-x', Temp) and not ShouldSkip(Temp) then
    Style.OverflowX := Temp.Trim.ToLower;
  if Decls.TryGetValue('overflow-y', Temp) and not ShouldSkip(Temp) then
    Style.OverflowY := Temp.Trim.ToLower;

  if Decls.TryGetValue('word-break', Temp) and not ShouldSkip(Temp) then
    Style.WordBreak := Temp.ToLower;
  if Decls.TryGetValue('overflow-wrap', Temp) and not ShouldSkip(Temp) then
    Style.OverflowWrap := Temp.ToLower;
  if Decls.TryGetValue('word-wrap', Temp) and not ShouldSkip(Temp) then
    Style.OverflowWrap := Temp.ToLower;  // word-wrap is legacy alias
  if Decls.TryGetValue('hyphens', Temp) and not ShouldSkip(Temp) then
    Style.Hyphens := Temp.Trim.ToLower;

  if Decls.TryGetValue('text-overflow', Temp) and not ShouldSkip(Temp) then
    Style.TextOverflow := Temp.ToLower;
  if (Decls.TryGetValue('-webkit-line-clamp', Temp) or Decls.TryGetValue('line-clamp', Temp)) and not ShouldSkip(Temp) then
    Style.LineClamp := StrToIntDef(Trim(Temp), 0);

  // box-shadow: one or more (comma-separated) shadows, each
  //   [inset] offsetX offsetY [blur [spread]] [color]   — first listed paints on top
  if Decls.TryGetValue('box-shadow', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Temp.Trim, 'none') then
    begin
      Style.BoxShadow.Active := False;
      Style.BoxShadowCount := 0;
    end
    else
    begin
      SParts := SplitTopLevelComma(Temp.Trim);
      Style.BoxShadowCount := 0;
      for SP in SParts do
      begin
        if Trim(SP) = '' then Continue;
        if Style.BoxShadowCount > High(Style.BoxShadows) then Break;   // cap at 8
        Style.BoxShadows[Style.BoxShadowCount] := ParseOneBoxShadow(SP, Style.FontSize);
        Inc(Style.BoxShadowCount);
      end;
      if Style.BoxShadowCount > 0 then Style.BoxShadow := Style.BoxShadows[0]
      else Style.BoxShadow.Active := False;
    end;
  end;

  // outline: <width> [<style>] <color>   (any order, space-separated)
  if Decls.TryGetValue('outline', Temp) and not ShouldSkip(Temp) then
  begin
    OutlineStr := Temp.Trim.ToLower;
    if (OutlineStr = 'none') or (OutlineStr = '0') then
    begin
      Style.OutlineWidth := 0;
      Style.OutlineStyle := 'none';
    end
    else
    begin
      // Default: solid, current color
      Style.OutlineStyle := 'solid';
      Style.OutlineColor := Style.Color;
      Style.OutlineWidth := 0;
      OParts := OutlineStr.Split([' ']);
      for OP in OParts do
      begin
        OT := OP.Trim;
        if OT = '' then Continue;
        if (OT = 'solid') or (OT = 'dashed') or (OT = 'dotted') or
           (OT = 'double') or (OT = 'groove') or (OT = 'ridge') or
           (OT = 'inset') or (OT = 'outset') then
          Style.OutlineStyle := OT
        else if (OT.EndsWith('px')) or (OT.EndsWith('em')) or (OT.EndsWith('rem')) or
                (OT = '0') or (StrToFloatDef(OT, Single.MaxValue) <> Single.MaxValue) then
          Style.OutlineWidth := ParseLength(OT, Style.FontSize)
        else
          Style.OutlineColor := ParseColor(OT);
      end;
    end;
  end;
  if Decls.TryGetValue('outline-width', Temp) and not ShouldSkip(Temp) then
    Style.OutlineWidth := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('outline-color', Temp) and not ShouldSkip(Temp) then
    Style.OutlineColor := ParseColor(Temp);
  if Decls.TryGetValue('outline-style', Temp) and not ShouldSkip(Temp) then
    Style.OutlineStyle := Temp.Trim.ToLower;
  if Decls.TryGetValue('outline-offset', Temp) and not ShouldSkip(Temp) then
    Style.OutlineOffset := ParseLength(Temp, Style.FontSize);

  if Decls.TryGetValue('float', Temp) and not ShouldSkip(Temp) then
  begin
    FloatStr := Temp.Trim.ToLower;
    if (FloatStr = 'left') or (FloatStr = 'right') or (FloatStr = 'none') then
      Style.CSSFloat := FloatStr;
  end;
  if Decls.TryGetValue('clear', Temp) and not ShouldSkip(Temp) then
  begin
    ClrStr := Temp.Trim.ToLower;
    if (ClrStr = 'left') or (ClrStr = 'right') or (ClrStr = 'both') or
       (ClrStr = 'none') then
      Style.CSSClear := ClrStr;
  end;

  // Flexbox container properties
  if Decls.TryGetValue('flex-flow', Temp) and not ShouldSkip(Temp) then
  begin
    // flex-flow: <flex-direction> || <flex-wrap>  (either order, one or both)
    OvParts := Temp.Trim.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty);
    for GP1 := 0 to High(OvParts) do
      if (OvParts[GP1] = 'row') or (OvParts[GP1] = 'row-reverse') or
         (OvParts[GP1] = 'column') or (OvParts[GP1] = 'column-reverse') then
        Style.FlexDirection := OvParts[GP1]
      else if (OvParts[GP1] = 'nowrap') or (OvParts[GP1] = 'wrap') or
              (OvParts[GP1] = 'wrap-reverse') then
        Style.FlexWrap := OvParts[GP1];
  end;
  if Decls.TryGetValue('flex-direction', Temp) and not ShouldSkip(Temp) then
    Style.FlexDirection := Temp.Trim.ToLower;
  if Decls.TryGetValue('flex-wrap', Temp) and not ShouldSkip(Temp) then
    Style.FlexWrap := Temp.Trim.ToLower;
  if Decls.TryGetValue('justify-content', Temp) and not ShouldSkip(Temp) then
    Style.JustifyContent := Temp.Trim.ToLower;
  // place-* shorthands: <align> [<justify>] (one value = both). Applied BEFORE
  // the longhands below so an explicit align-items/justify-items still wins.
  if Decls.TryGetValue('place-items', Temp) and not ShouldSkip(Temp) then
  begin
    OvParts := Temp.Trim.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty);
    if Length(OvParts) >= 1 then Style.AlignItems := OvParts[0];
    if Length(OvParts) >= 2 then Style.JustifyItems := OvParts[1]
    else if Length(OvParts) >= 1 then Style.JustifyItems := OvParts[0];
  end;
  if Decls.TryGetValue('place-self', Temp) and not ShouldSkip(Temp) then
  begin
    OvParts := Temp.Trim.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty);
    if Length(OvParts) >= 1 then Style.AlignSelf := OvParts[0];
    if Length(OvParts) >= 2 then Style.JustifySelf := OvParts[1]
    else if Length(OvParts) >= 1 then Style.JustifySelf := OvParts[0];
  end;
  if Decls.TryGetValue('place-content', Temp) and not ShouldSkip(Temp) then
  begin
    OvParts := Temp.Trim.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty);
    if Length(OvParts) >= 1 then Style.AlignContent := OvParts[0];
    if Length(OvParts) >= 2 then Style.JustifyContent := OvParts[1]
    else if Length(OvParts) >= 1 then Style.JustifyContent := OvParts[0];
  end;
  if Decls.TryGetValue('align-items', Temp) and not ShouldSkip(Temp) then
    Style.AlignItems := Temp.Trim.ToLower;
  if Decls.TryGetValue('justify-items', Temp) and not ShouldSkip(Temp) then
    Style.JustifyItems := Temp.Trim.ToLower;
  if Decls.TryGetValue('justify-self', Temp) and not ShouldSkip(Temp) then
    Style.JustifySelf := Temp.Trim.ToLower;
  if Decls.TryGetValue('align-content', Temp) and not ShouldSkip(Temp) then
    Style.AlignContent := Temp.Trim.ToLower;
  if Decls.TryGetValue('align-self', Temp) and not ShouldSkip(Temp) then
    Style.AlignSelf := Temp.Trim.ToLower;
  if Decls.TryGetValue('order', Temp) and not ShouldSkip(Temp) then
    Style.CSSOrder := StrToIntDef(Trim(Temp), 0);
  if Decls.TryGetValue('gap', Temp) and not ShouldSkip(Temp) then
  begin
    // gap: <row> [<column>]  (one value = both axes)
    OvParts := Temp.Trim.Split([' '], TStringSplitOptions.ExcludeEmpty);
    Style.RowGap := ParseLength(OvParts[0], Style.FontSize);
    if Length(OvParts) >= 2 then Style.ColGap := ParseLength(OvParts[1], Style.FontSize)
    else Style.ColGap := Style.RowGap;
    Style.FlexGap := Style.RowGap;
  end;
  if Decls.TryGetValue('column-gap', Temp) and not ShouldSkip(Temp) then
  begin Style.FlexGap := ParseLength(Temp, Style.FontSize); Style.ColGap := Style.FlexGap; end;
  if Decls.TryGetValue('row-gap', Temp) and not ShouldSkip(Temp) then
  begin Style.FlexGap := ParseLength(Temp, Style.FontSize); Style.RowGap := Style.FlexGap; end;
  // CSS multi-column: column-count / column-width, and the `columns` shorthand
  // ("<width> || <count>", either order; a unitless number is the count).
  if Decls.TryGetValue('column-count', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'auto') then Style.ColumnCount := 0
    else Style.ColumnCount := StrToIntDef(Trim(Temp), 0);
  end;
  if Decls.TryGetValue('column-width', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'auto') then Style.ColumnWidth := -1
    else Style.ColumnWidth := ParseLength(Temp, Style.FontSize);
  end;
  if Decls.TryGetValue('columns', Temp) and not ShouldSkip(Temp) then
  begin
    Style.ColumnCount := 0; Style.ColumnWidth := -1;
    for OvPart in Trim(Temp).Split([' '], TStringSplitOptions.ExcludeEmpty) do
    begin
      if SameText(OvPart, 'auto') then Continue;
      if (Pos('n', LowerCase(OvPart)) = 0) and (StrToIntDef(OvPart, -999) <> -999) then
        Style.ColumnCount := StrToIntDef(OvPart, 0)      // unitless integer = count
      else
        Style.ColumnWidth := ParseLength(OvPart, Style.FontSize);  // a length = width
    end;
  end;
  // column-rule (width || style || color), like the outline shorthand
  if Decls.TryGetValue('column-rule', Temp) and not ShouldSkip(Temp) then
  begin
    Style.ColumnRuleStyle := 'solid';
    Style.ColumnRuleColor := Style.Color;
    Style.ColumnRuleWidth := 3;   // 'medium'
    for OP in Temp.Trim.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty) do
    begin
      OT := OP.Trim;
      if (OT = 'none') or (OT = 'hidden') then Style.ColumnRuleStyle := 'none'
      else if (OT = 'solid') or (OT = 'dashed') or (OT = 'dotted') or (OT = 'double') then
        Style.ColumnRuleStyle := OT
      else if OT.EndsWith('px') or OT.EndsWith('em') or OT.EndsWith('rem') or (OT = '0') or
              (StrToFloatDef(OT, Single.MaxValue) <> Single.MaxValue) then
        Style.ColumnRuleWidth := ParseLength(OT, Style.FontSize)
      else
        Style.ColumnRuleColor := ParseColor(OT);
    end;
  end;
  if Decls.TryGetValue('column-rule-width', Temp) and not ShouldSkip(Temp) then
    Style.ColumnRuleWidth := ParseLength(Temp, Style.FontSize);
  if Decls.TryGetValue('column-rule-style', Temp) and not ShouldSkip(Temp) then
    Style.ColumnRuleStyle := Temp.Trim.ToLower;
  if Decls.TryGetValue('column-rule-color', Temp) and not ShouldSkip(Temp) then
    Style.ColumnRuleColor := ParseColor(Temp);
  if Decls.TryGetValue('column-span', Temp) and not ShouldSkip(Temp) then
    Style.ColumnSpan := Temp.Trim.ToLower;
  // CSS Grid templates + item placement
  if Decls.TryGetValue('grid-template-columns', Temp) and not ShouldSkip(Temp) then
    Style.GridTemplateColumns := Temp.Trim.ToLower;
  if Decls.TryGetValue('grid-template-rows', Temp) and not ShouldSkip(Temp) then
    Style.GridTemplateRows := Temp.Trim.ToLower;
  if Decls.TryGetValue('grid-auto-rows', Temp) and not ShouldSkip(Temp) then
    Style.GridAutoRows := Temp.Trim.ToLower;
  if Decls.TryGetValue('grid-column', Temp) and not ShouldSkip(Temp) then
    Style.GridColumn := Temp.Trim.ToLower;
  if Decls.TryGetValue('grid-row', Temp) and not ShouldSkip(Temp) then
    Style.GridRow := Temp.Trim.ToLower;
  if Decls.TryGetValue('grid-template-areas', Temp) and not ShouldSkip(Temp) then
    Style.GridTemplateAreas := Temp.Trim;   // keep case (area names are case-sensitive)
  if Decls.TryGetValue('grid-area', Temp) and not ShouldSkip(Temp) then
    Style.GridArea := Temp.Trim;

  // Flexbox item properties — `flex` is a shorthand for grow/shrink/basis.
  if Decls.TryGetValue('flex', Temp) and not ShouldSkip(Temp) then
  begin
    FlexStr := Temp.Trim.ToLower;
    if FlexStr = 'auto' then
    begin
      Style.FlexGrow := 1; Style.FlexShrink := 1; Style.FlexBasis := -1;
    end
    else if FlexStr = 'none' then
    begin
      Style.FlexGrow := 0; Style.FlexShrink := 0; Style.FlexBasis := -1;
    end
    else
    begin
      FlexParts := FlexStr.Split([' ']);
      if Length(FlexParts) >= 1 then Style.FlexGrow := StrToFloatDef(FlexParts[0], 0);
      if Length(FlexParts) >= 2 then Style.FlexShrink := StrToFloatDef(FlexParts[1], 1)
      else Style.FlexShrink := 1;
      if Length(FlexParts) >= 3 then Style.FlexBasis := ParseLength(FlexParts[2], Style.FontSize)
      else Style.FlexBasis := 0;  // single-number `flex: 1` -> basis 0
    end;
  end;
  if Decls.TryGetValue('flex-grow', Temp) and not ShouldSkip(Temp) then
    Style.FlexGrow := StrToFloatDef(Temp.Trim, 0);
  if Decls.TryGetValue('flex-shrink', Temp) and not ShouldSkip(Temp) then
    Style.FlexShrink := StrToFloatDef(Temp.Trim, 1);
  if Decls.TryGetValue('flex-basis', Temp) and not ShouldSkip(Temp) then
    Style.FlexBasis := ParseLength(Temp, Style.FontSize);

  // text-shadow: offsetX offsetY [blur] color  (similar form to box-shadow)
  if Decls.TryGetValue('text-shadow', Temp) and not ShouldSkip(Temp) then
  begin
    TsStr := Temp.Trim.ToLower;
    if (TsStr = 'none') or (TsStr = '') then
      Style.TextShadowActive := False
    else
    begin
      Style.TextShadowActive := True;
      Style.TextShadowColor := $80000000;  // default semi-transparent black
      TsParts := TsStr.Split([' ']);
      SetLength(Nums, 0);
      for TsP in TsParts do
      begin
        TsT := TsP.Trim;
        if TsT = '' then Continue;
        if TsT.EndsWith('px') or TsT.EndsWith('em') or TsT.EndsWith('rem') or
           (TsT = '0') or (StrToFloatDef(TsT, Single.MaxValue) <> Single.MaxValue) then
        begin
          SetLength(Nums, Length(Nums) + 1);
          Nums[High(Nums)] := ParseLength(TsT, Style.FontSize);
        end
        else
          Style.TextShadowColor := ParseColor(TsT);
      end;
      if Length(Nums) >= 1 then Style.TextShadowOffsetX := Nums[0];
      if Length(Nums) >= 2 then Style.TextShadowOffsetY := Nums[1];
      if Length(Nums) >= 3 then Style.TextShadowBlur    := Nums[2]
      else Style.TextShadowBlur := 0;
    end;
  end;

  // background-position: keywords (top/right/bottom/left/center) +
  // percentages + lengths. Two values: horizontal first, vertical second.
  if Decls.TryGetValue('background-position', Temp) and not ShouldSkip(Temp) then
  begin
    BgParts := Temp.Trim.ToLower.Split([' ']);
    if Length(BgParts) >= 1 then
    begin
      if BgParts[0] = 'left' then Style.BgPosX := 0
      else if BgParts[0] = 'center' then Style.BgPosX := -50  // 50% sentinel
      else if BgParts[0] = 'right' then Style.BgPosX := -100
      else Style.BgPosX := ParseLength(BgParts[0], Style.FontSize);
    end;
    if Length(BgParts) >= 2 then
    begin
      if BgParts[1] = 'top' then Style.BgPosY := 0
      else if BgParts[1] = 'center' then Style.BgPosY := -50
      else if BgParts[1] = 'bottom' then Style.BgPosY := -100
      else Style.BgPosY := ParseLength(BgParts[1], Style.FontSize);
    end
    else if (Length(BgParts) = 1) and (BgParts[0] = 'center') then
      Style.BgPosY := -50;  // single 'center' applies to both axes
  end;

  // background-repeat
  if Decls.TryGetValue('background-repeat', Temp) and not ShouldSkip(Temp) then
    Style.BgRepeat := Temp.Trim.ToLower;

  // linear-gradient / radial-gradient — from background-image OR the background
  // shorthand. All colour stops (up to 8) + positions are captured for a real
  // multi-stop gradient; Start/End/Angle are kept as a fallback.
  GradientSrc := '';
  if Decls.TryGetValue('background-image', Temp) and not ShouldSkip(Temp) then
    if Temp.ToLower.Contains('gradient(') then GradientSrc := Temp;
  if (GradientSrc = '') and Decls.TryGetValue('background', Temp) and not ShouldSkip(Temp) then
    if Temp.ToLower.Contains('gradient(') then GradientSrc := Temp;
  if GradientSrc <> '' then
  begin
    GSrc := GradientSrc;
    GLower := GSrc.ToLower;
    Style.BgGradientRepeating := GLower.Contains('repeating-');
    Style.BgGradientConic := GLower.Contains('conic-gradient(');
    Style.BgGradientRadial := GLower.Contains('radial-gradient(');
    if Style.BgGradientConic then GP1 := GLower.IndexOf('conic-gradient(') + 14
    else if Style.BgGradientRadial then GP1 := GLower.IndexOf('radial-gradient(') + 15
    else GP1 := GLower.IndexOf('linear-gradient(') + 15;
    GP2 := GLower.LastIndexOf(')');
    if (GP1 >= 14) and (GP2 > GP1) then
    begin
      GInner := GSrc.Substring(GP1 + 1, GP2 - GP1 - 1);
      GArgs := SplitTopLevelCommas(GInner);
      Style.BgGradientAngle := 180;  // linear default `to bottom`; conic `from` angle
      if Style.BgGradientConic then Style.BgGradientAngle := 0;
      SetLength(GColors, 0);
      Style.GradStopCount := 0;
      for GArg in GArgs do
      begin
        GAngleStr := GArg.Trim.ToLower;
        if GAngleStr.EndsWith('deg') then
          Style.BgGradientAngle := StrToFloatDef(GAngleStr.Substring(0, GAngleStr.Length - 3), 180)
        else if GAngleStr.StartsWith('from ') then   // conic `from <angle>`
          Style.BgGradientAngle := StrToFloatDef(
            Trim(GAngleStr.Substring(5).Replace('deg', '')), 0)
        else if GAngleStr.StartsWith('to ') then
        begin
          if GAngleStr = 'to top' then Style.BgGradientAngle := 0
          else if GAngleStr = 'to right' then Style.BgGradientAngle := 90
          else if GAngleStr = 'to bottom' then Style.BgGradientAngle := 180
          else if GAngleStr = 'to left' then Style.BgGradientAngle := 270;
        end
        else if GAngleStr.StartsWith('circle') or GAngleStr.StartsWith('ellipse')
             or GAngleStr.StartsWith('at ') or GAngleStr.StartsWith('closest')
             or GAngleStr.StartsWith('farthest') then
          // radial/conic shape/size/position keywords — accepted, not modelled yet
        else
          ParseGradientStop(GArg.Trim, Style);   // "colour [pos [pos]]"
      end;
      // repeating: the stripe period = the last px stop position (e.g. 16px)
      Style.BgGradientPeriodPx := 0;
      if Style.BgGradientRepeating and (Style.GradStopCount > 0) then
        Style.BgGradientPeriodPx := Style.GradStopPosPx[Style.GradStopCount - 1];
      if Style.GradStopCount >= 2 then
      begin
        Style.BgGradientStart := Style.GradStopColors[0];
        Style.BgGradientEnd := Style.GradStopColors[Style.GradStopCount - 1];
        Style.BgGradientActive := True;
      end;
    end;
  end;

  // CSS transform: parse a chain of translate/rotate/scale function
  // calls into the per-axis fields. Multiple transforms compose in
  // CSS order; we aggregate translate offsets, multiply scales,
  // and sum rotation. Functions we don't recognise are skipped.
  if Decls.TryGetValue('transform', Temp) and not ShouldSkip(Temp) then
  begin
    TfStr := Temp.Trim.ToLower;
    if (TfStr = 'none') or (TfStr = '') then
    begin
      Style.TransformActive := False;
      Style.TransformScaleX := 1;
      Style.TransformScaleY := 1;
    end
    else
    begin
      Style.TransformActive := True;
      TfPos := 0;
      while TfPos < TfStr.Length do
      begin
        // Skip whitespace / commas
        while (TfPos < TfStr.Length) and ((TfStr.Chars[TfPos] = ' ') or (TfStr.Chars[TfPos] = ',')) do
          Inc(TfPos);
        if TfPos >= TfStr.Length then Break;
        // Function name up to '('
        NameStart := TfPos;
        while (TfPos < TfStr.Length) and (TfStr.Chars[TfPos] <> '(') do Inc(TfPos);
        if TfPos >= TfStr.Length then Break;
        FnName := TfStr.Substring(NameStart, TfPos - NameStart).Trim;
        Inc(TfPos); // skip '('
        ArgStart := TfPos;
        // Balance nested parens so a calc()/min()/max() argument (which has its
        // own parens) isn't truncated at its inner ')'. The function's own
        // closing ')' is the one at depth 0.
        TfDepth := 0;
        while (TfPos < TfStr.Length) and
              ((TfStr.Chars[TfPos] <> ')') or (TfDepth > 0)) do
        begin
          if TfStr.Chars[TfPos] = '(' then Inc(TfDepth)
          else if TfStr.Chars[TfPos] = ')' then Dec(TfDepth);
          Inc(TfPos);
        end;
        ArgStr := TfStr.Substring(ArgStart, TfPos - ArgStart);
        if TfPos < TfStr.Length then Inc(TfPos);  // skip ')'
        TfArgs := ArgStr.Split([',']);

        if FnName = 'translate' then
        begin
          if Length(TfArgs) >= 1 then
            AccumTranslateArg(TfArgs[0], Style.FontSize, Style.TransformTranslateX, Style.TransformTranslateXPct);
          if Length(TfArgs) >= 2 then
            AccumTranslateArg(TfArgs[1], Style.FontSize, Style.TransformTranslateY, Style.TransformTranslateYPct);
        end
        else if FnName = 'translatex' then
        begin
          if Length(TfArgs) >= 1 then
            AccumTranslateArg(TfArgs[0], Style.FontSize, Style.TransformTranslateX, Style.TransformTranslateXPct);
        end
        else if FnName = 'translatey' then
        begin
          if Length(TfArgs) >= 1 then
            AccumTranslateArg(TfArgs[0], Style.FontSize, Style.TransformTranslateY, Style.TransformTranslateYPct);
        end
        else if FnName = 'rotate' then
        begin
          if Length(TfArgs) >= 1 then
          begin
            AStr := TfArgs[0].Trim;
            if AStr.EndsWith('deg') then AStr := AStr.Substring(0, AStr.Length - 3);
            Style.TransformRotate := Style.TransformRotate + StrToFloatDef(AStr, 0);
          end;
        end
        else if FnName = 'scale' then
        begin
          if Length(TfArgs) >= 1 then
            Style.TransformScaleX := Style.TransformScaleX * StrToFloatDef(TfArgs[0].Trim, 1);
          if Length(TfArgs) >= 2 then
            Style.TransformScaleY := Style.TransformScaleY * StrToFloatDef(TfArgs[1].Trim, 1)
          else if Length(TfArgs) >= 1 then
            Style.TransformScaleY := Style.TransformScaleY * StrToFloatDef(TfArgs[0].Trim, 1);
        end
        else if FnName = 'scalex' then
        begin
          if Length(TfArgs) >= 1 then
            Style.TransformScaleX := Style.TransformScaleX * StrToFloatDef(TfArgs[0].Trim, 1);
        end
        else if FnName = 'scaley' then
        begin
          if Length(TfArgs) >= 1 then
            Style.TransformScaleY := Style.TransformScaleY * StrToFloatDef(TfArgs[0].Trim, 1);
        end
        else if (FnName = 'skew') or (FnName = 'skewx') then
        begin
          AStr := TfArgs[0].Trim;
          if AStr.EndsWith('deg') then AStr := AStr.Substring(0, AStr.Length - 3);
          Style.TransformSkewX := Style.TransformSkewX + StrToFloatDef(AStr, 0);
          if (FnName = 'skew') and (Length(TfArgs) >= 2) then
          begin
            AStr := TfArgs[1].Trim;
            if AStr.EndsWith('deg') then AStr := AStr.Substring(0, AStr.Length - 3);
            Style.TransformSkewY := Style.TransformSkewY + StrToFloatDef(AStr, 0);
          end;
        end
        else if FnName = 'skewy' then
        begin
          AStr := TfArgs[0].Trim;
          if AStr.EndsWith('deg') then AStr := AStr.Substring(0, AStr.Length - 3);
          Style.TransformSkewY := Style.TransformSkewY + StrToFloatDef(AStr, 0);
        end
        else if FnName = 'matrix' then
        begin
          // matrix(a,b,c,d,e,f) — replaces the current transform basis
          if Length(TfArgs) >= 6 then
          begin
            Style.TransformMat[0] := StrToFloatDef(TfArgs[0].Trim, 1);
            Style.TransformMat[1] := StrToFloatDef(TfArgs[1].Trim, 0);
            Style.TransformMat[2] := StrToFloatDef(TfArgs[2].Trim, 0);
            Style.TransformMat[3] := StrToFloatDef(TfArgs[3].Trim, 1);
            Style.TransformMat[4] := StrToFloatDef(TfArgs[4].Trim, 0);
            Style.TransformMat[5] := StrToFloatDef(TfArgs[5].Trim, 0);
            Style.TransformMatrixSet := True;
          end;
        end;
      end;
      // build a 4x4 for the whole chain; flag if any 3D function was present
      Style.Transform3DSet := Build3DTransform(TfStr, Style.TransformM3D);
    end;
  end;

  // perspective property (viewing distance) — establishes 3D for descendants;
  // here we also honour it on the element's own transform for the common case.
  if Decls.TryGetValue('perspective', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.Perspective := 0
    else Style.Perspective := TComputedStyle.ParseLength(Trim(Temp), 16);
  end;
  if Decls.TryGetValue('perspective-origin', Temp) and not ShouldSkip(Temp) then
  begin
    OvParts := Temp.Trim.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty);
    if Length(OvParts) >= 1 then Style.PerspectiveOriginX := OriginToken(OvParts[0], True);
    if Length(OvParts) >= 2 then Style.PerspectiveOriginY := OriginToken(OvParts[1], False)
    else Style.PerspectiveOriginY := -50;
  end;
  if (Decls.TryGetValue('transform-style', Temp) or Decls.TryGetValue('-webkit-transform-style', Temp))
     and not ShouldSkip(Temp) then
    Style.Preserve3D := SameText(Trim(Temp), 'preserve-3d');
  if (Decls.TryGetValue('backface-visibility', Temp) or Decls.TryGetValue('-webkit-backface-visibility', Temp))
     and not ShouldSkip(Temp) then
    Style.BackfaceHidden := SameText(Trim(Temp), 'hidden');

  // transform-origin: <x> [<y>]  — keyword/px/% (default 50% 50%)
  if Decls.TryGetValue('transform-origin', Temp) and not ShouldSkip(Temp) then
  begin
    OvParts := Temp.Trim.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty);
    if Length(OvParts) >= 1 then Style.TransformOriginX := OriginToken(OvParts[0], True);
    if Length(OvParts) >= 2 then Style.TransformOriginY := OriginToken(OvParts[1], False)
    else Style.TransformOriginY := -50;
  end;

  // clip-path: inset()/circle()/ellipse()/polygon() — tessellated to a polygon
  // at paint time in box coords (see PaintBoxEx). 'none' clears it.
  if Decls.TryGetValue('clip-path', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.ClipPath := ''
    else Style.ClipPath := Trim(Temp);
  end;
  if Decls.TryGetValue('filter', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.Filter := ''
    else Style.Filter := Trim(Temp);
  end;
  if Decls.TryGetValue('backdrop-filter', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.BackdropFilter := ''
    else Style.BackdropFilter := Trim(Temp);
  end;
  if Decls.TryGetValue('-webkit-backdrop-filter', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.BackdropFilter := ''
    else Style.BackdropFilter := Trim(Temp);
  end;
  if Decls.TryGetValue('mask-image', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.MaskImage := '' else Style.MaskImage := Trim(Temp);
  end;
  if Decls.TryGetValue('-webkit-mask-image', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.MaskImage := '' else Style.MaskImage := Trim(Temp);
  end;
  if Decls.TryGetValue('mask', Temp) and not ShouldSkip(Temp) then
  begin
    // shorthand keeps the whole value; the compositor parses image + geometry
    if SameText(Trim(Temp), 'none') then Style.MaskImage := ''
    else if (Pos('gradient(', LowerCase(Temp)) > 0) or (Pos('url(', LowerCase(Temp)) > 0) then
      Style.MaskImage := Trim(Temp);
  end;
  if Decls.TryGetValue('-webkit-mask', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'none') then Style.MaskImage := ''
    else if (Pos('gradient(', LowerCase(Temp)) > 0) or (Pos('url(', LowerCase(Temp)) > 0) then
      Style.MaskImage := Trim(Temp);
  end;
  // mask-mode / -size / -position / -repeat longhands: fold onto the image spec
  // so the compositor's geometry parser (ParseMaskGeom) sees their keywords.
  // Only for url() image masks — a gradient spec must reach ApplyGradientMask clean.
  if (Style.MaskImage <> '') and (Pos('url(', LowerCase(Style.MaskImage)) > 0) then
  begin
    if (Decls.TryGetValue('mask-mode', Temp) or Decls.TryGetValue('-webkit-mask-mode', Temp))
       and not ShouldSkip(Temp) then Style.MaskImage := Style.MaskImage + ' ' + Trim(Temp);
    if (Decls.TryGetValue('mask-position', Temp) or Decls.TryGetValue('-webkit-mask-position', Temp))
       and not ShouldSkip(Temp) then Style.MaskImage := Style.MaskImage + ' ' + Trim(Temp);
    if (Decls.TryGetValue('mask-size', Temp) or Decls.TryGetValue('-webkit-mask-size', Temp))
       and not ShouldSkip(Temp) then Style.MaskImage := Style.MaskImage + ' / ' + Trim(Temp);
    if (Decls.TryGetValue('mask-repeat', Temp) or Decls.TryGetValue('-webkit-mask-repeat', Temp))
       and not ShouldSkip(Temp) then Style.MaskImage := Style.MaskImage + ' ' + Trim(Temp);
  end;
  // mask-composite: how a multi-layer mask combines (add/subtract/intersect/
  // exclude, one per layer boundary). Folded as a sentinel the compositor reads.
  if (Style.MaskImage <> '')
     and (Decls.TryGetValue('mask-composite', Temp) or Decls.TryGetValue('-webkit-mask-composite', Temp))
     and not ShouldSkip(Temp) then
    Style.MaskImage := Style.MaskImage + ' ##composite=' + LowerCase(Trim(Temp));
  if Decls.TryGetValue('mix-blend-mode', Temp) and not ShouldSkip(Temp) then
  begin
    if SameText(Trim(Temp), 'normal') then Style.MixBlendMode := ''
    else Style.MixBlendMode := LowerCase(Trim(Temp));
  end;
  if Decls.TryGetValue('background-blend-mode', Temp) and not ShouldSkip(Temp) then
  begin
    // a list (per background layer) — we model one image/gradient layer, take the first
    Temp := Trim(Temp);
    if Pos(',', Temp) > 0 then Temp := Trim(Copy(Temp, 1, Pos(',', Temp) - 1));
    if SameText(Temp, 'normal') then Style.BackgroundBlendMode := ''
    else Style.BackgroundBlendMode := LowerCase(Temp);
  end;
end;

end.
