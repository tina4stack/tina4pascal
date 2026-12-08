package com.tina4.pascal;

import android.content.Context;
import android.graphics.Canvas;
import android.media.MediaPlayer;
import android.net.Uri;
import android.os.SystemClock;
import android.text.InputType;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputMethodManager;
import android.widget.FrameLayout;
import android.widget.MediaController;
import android.widget.VideoView;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.Map;

/**
 * The whole UI: a single custom View whose every pixel is drawn by the native
 * Tina4 renderer (libtina4.so). onDraw hands the native side an android Canvas;
 * the Pascal core lays out the HTML and paints straight onto it. Touches drive
 * scrolling / onclick natively; typed characters are forwarded to nativeKey.
 */
public class Tina4View extends View implements Runnable,
        MediaPlayer.OnPreparedListener, MediaPlayer.OnCompletionListener {

    static { System.loadLibrary("tina4"); }

    private native void nativeSetHtml(String html);
    private native void nativePaint(Canvas canvas, int w, int h, float density);
    private native void nativeSheepPaint(Canvas canvas, int w, int h, float density); // ThreePascal demo: walking ram
    // ThreePascal 3D demo: when true onDraw renders the walking ram (pure-software
    // 3D) instead of the HTML page, self-invalidating each vsync for animation.
    public static final boolean SHEEP_DEMO = false;
    private native int  nativeTouch(int action, float x, float y);
    private native int  nativeTick();
    private native int  nativeAnimActive();   // 1 if last paint has live animation
    private native void nativeSetAssetBase(String dir);   // base for relative <img src>

    /** Base dir a relative &lt;img src="assets/…"&gt; resolves against (filesDir). */
    public void setAssetBase(String dir) { nativeSetAssetBase(dir); }
    private native void nativeSetDataDir(String dir);    // folder for the key-value store

    /** Writable folder the key-value store keeps its file in (filesDir). */
    public void setDataDir(String dir) { nativeSetDataDir(dir); }
    private native int  nativeWantsKeyboard();
    private native void nativeBlur();
    private native int  nativeBlinkCaret();
    native void nativeKey(int codepoint);        // package-visible for KeyInput
    native int  nativeFocusKind();               // 0 none, 1 text, 2 textarea
    private native int nativeFocusNext();        // move to next field; new kind (0=none)
    private native void nativeSetFile(String name);   // picked filename → the <input type=file>
    private native void nativeSetPhoto(String path);  // captured image path → <img id="shot">
    private native void nativeSetRecording(String path); // recorded audio path → <recorder>/<audio id="rec">
    private native void nativeShareResult(int status, String activity, String error);
    private native String nativeAudioSrc();              // src of the toggled <audio controls>
    private native int    nativeAudioWantPlay();         // 1 = the tap asked to play, 0 = pause
    private native void   nativeSetAudioProgress(float fraction, int playing); // elapsed 0..1 + sounding
    private native int    nativeEmbedCount();          // laid-out <video> boxes
    private native float[] nativeEmbedRect(int index); // [x,y,w,h] in CSS px (scroll applied)
    private native String  nativeEmbedSrc(int index);  // the video source URL
    private native int     nativeEmbedFlags(int index);// 1 controls·2 autoplay·4 loop·8 muted
    private native int     nativeEmbedKind(int index); // 0 = video · 1 = audio · 2 = barcode-scanner
    private native String  nativeEmbedFormats(int index);          // scanner symbologies
    private native int     nativeScanResult(int index, String value, String format); // report a decode
    private native void    nativeSetAudioLevel(float level);        // live mic level 0..1 → [data-vu]

    /** E1: push the live mic level (0..1) into the engine and repaint the VU meter. */
    public void pushAudioLevel(float level) { nativeSetAudioLevel(level); invalidate(); }

    /** Called by MainActivity once the system file picker returns a name. */
    void onFilePicked(String name) { nativeSetFile(name); invalidate(); }

    /** Called by MainActivity once a photo has been captured and saved to path. */
    void onPhotoCaptured(String path) { nativeSetPhoto(path); invalidate(); }

    /** <recorder> tapped: start/stop mic capture via MainActivity. */
    private void startRecording() {
        Context c = getContext();
        if (c instanceof MainActivity) ((MainActivity) c).startRecording(this);
    }
    private void stopRecording() {
        Context c = getContext();
        if (c instanceof MainActivity) ((MainActivity) c).stopRecording();
    }
    /** Called by MainActivity when capture finishes (path, or "" on failure). */
    void onRecordingDone(String path) { nativeSetRecording(path); invalidate(); }
    void onShareResult(int status, String activity, String error) {
        nativeShareResult(status, activity, error); invalidate();
    }

    // engine-drawn <audio controls>: one MediaPlayer for the clip the user toggled,
    // with a static-nested ticker pushing the elapsed fraction back (the engine
    // draws the play/pause bar). Static nested + explicit listeners keep d8 happy.
    private MediaPlayer audioPlayer;    // null when none loaded
    private String audioSrc;            // src currently loaded (so a re-play resumes)
    private final AudioTicker audioTicker = new AudioTicker(this);

    /** The engine fired TINA_AUDIO_TOGGLE and already flipped the control's state;
     *  read which way and drive the MediaPlayer to match. */
    private void toggleAudio() {
        String src = nativeAudioSrc();
        if (nativeAudioWantPlay() == 0) {                 // pause
            if (audioPlayer != null) { try { audioPlayer.pause(); } catch (Exception ignore) {} }
            removeCallbacks(audioTicker);
            pushAudioProgress(false);
            invalidate();
            return;
        }
        if (src == null || src.isEmpty()) { nativeSetAudioProgress(0f, 0); invalidate(); return; }
        // resolve a relative asset src (e.g. "tone.m4a") against the extracted
        // APK assets dir, the same base a relative <img src> uses; an absolute
        // path (the recorder clip) or a URL is used as-is.
        if (!src.startsWith("/") && !src.contains("://"))
            src = new java.io.File(new java.io.File(getContext().getFilesDir(), "assets"), src).getAbsolutePath();
        try {
            if (audioPlayer != null && src.equals(audioSrc)) {
                audioPlayer.start();                      // resume in place
                post(audioTicker);
            } else {
                if (audioPlayer != null) { audioPlayer.release(); audioPlayer = null; }
                audioPlayer = new MediaPlayer();
                audioPlayer.setDataSource(src);           // local path or URL
                audioPlayer.setOnPreparedListener(this);
                audioPlayer.setOnCompletionListener(this);
                audioSrc = src;
                audioPlayer.prepareAsync();               // starts in onPrepared (no UI block)
            }
        } catch (Exception e) {
            if (audioPlayer != null) { try { audioPlayer.release(); } catch (Exception ignore) {} audioPlayer = null; }
            audioSrc = null;
            nativeSetAudioProgress(0f, 0);
        }
        invalidate();
    }

    @Override public void onPrepared(MediaPlayer mp) { mp.start(); post(audioTicker); invalidate(); }

    @Override public void onCompletion(MediaPlayer mp) {
        nativeSetAudioProgress(0f, 0);                    // clip ended → glyph resets to play
        audioSrc = null;
        removeCallbacks(audioTicker);
        invalidate();
    }

    /** Push the elapsed fraction + sounding state to the engine (drives the bar). */
    void pushAudioProgress(boolean playing) {
        if (audioPlayer == null) { nativeSetAudioProgress(0f, playing ? 1 : 0); return; }
        int dur = 1, pos = 0;
        try { dur = Math.max(1, audioPlayer.getDuration()); } catch (Exception ignore) {}
        try { pos = audioPlayer.getCurrentPosition(); } catch (Exception ignore) {}
        float frac = pos / (float) dur;
        if (frac < 0f) frac = 0f; if (frac > 1f) frac = 1f;
        nativeSetAudioProgress(frac, playing ? 1 : 0);
        invalidate();
    }

    private boolean audioIsPlaying() {
        try { return audioPlayer != null && audioPlayer.isPlaying(); } catch (Exception e) { return false; }
    }

    // ~15fps progress pump while a clip sounds (static nested — d8/JDK-25 safe)
    private static final class AudioTicker implements Runnable {
        private final Tina4View v;
        AudioTicker(Tina4View v) { this.v = v; }
        public void run() {
            boolean playing = v.audioIsPlaying();
            v.pushAudioProgress(playing);
            if (playing) v.postDelayed(this, 66);
        }
    }

    // IME "Done": drop focus + hide the keyboard
    void imeDone() { nativeBlur(); hideKeyboard(); stopCaret(); invalidate(); }

    // IME "Next" / Tab: jump to the next input, or finish if there is none
    void imeNext() {
        if (nativeFocusNext() == 0) imeDone();
        else { restartIme(); startCaret(); invalidate(); }  // keyboard stays for the new field
    }

    // Enter pressed: newline inside a textarea, otherwise advance to the next field
    void imeEnter() {
        if (nativeFocusKind() == 2) { nativeKey(10); invalidate(); }
        else imeNext();
    }

    private void restartIme() {
        InputMethodManager imm =
            (InputMethodManager) getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
        if (imm != null) imm.restartInput(this);   // re-read inputType for the new field
    }

    // blinking text caret while an input is focused. Static nested class (with
    // an explicit view ref) — d8 8.2.2 chokes on JDK-25 non-static/anon classes.
    private final Blinker blinker = new Blinker(this);
    private static final class Blinker implements Runnable {
        private final Tina4View v;
        Blinker(Tina4View v) { this.v = v; }
        public void run() {
            if (v.nativeBlinkCaret() != 0) { v.invalidate(); v.postDelayed(this, 500); }
            else v.invalidate();
        }
    }
    private void startCaret() { removeCallbacks(blinker); postDelayed(blinker, 500); }
    private void stopCaret()  { removeCallbacks(blinker); }

    private final float density;

    public Tina4View(Context context) {
        super(context);
        density = getResources().getDisplayMetrics().density;
        setFocusable(true);
        setFocusableInTouchMode(true);
    }

    public void setHtml(String html) {
        nativeSetHtml(html);
        invalidate();
    }


    // Animation/fling ticker. The native side decays fling velocity AND advances
    // the shared anim clock (<lottie>, CSS transitions) by REAL elapsed time, so we
    // deliberately throttle repaints to ~30fps: on Android every draw call is a JNI
    // round-trip, and a full-document repaint at 60fps saturates the main thread
    // (janky scroll, laggy <video> overlay). 30fps halves that cost with no visible
    // slow-mo because the clock is wall-clock driven.
    private static final long FRAME_MS = 8;     // up to ~60fps; adaptive pacing (below) still
                                                // stretches the delay to the real paint cost
    private static final long MAX_DELAY = 750;   // floor of ~1.3fps on a very slow device
    private boolean ticking = false;
    // Adaptive frame pacing: wait between anim frames in proportion to how long the
    // LAST paint took, so a slow device (or a cold SwiftShader emulator, where the
    // first paints take seconds) always yields the main thread and can never starve
    // input/focus into an ANR. The anim clock is wall-clock driven, so a lower frame
    // rate slows nothing down — it just draws fewer frames.
    private long mNextDelay = FRAME_MS;

    @Override
    public void run() {
        ticking = false;
        int t = nativeTick();                    // 0 idle · 1 anim-only · 2 fling (content moving)
        if (t != 0) { postInvalidateOnAnimation(); ensureTicking(); }
    }
    // Post one throttled tick if none is pending. onDraw calls this whenever the
    // last paint marked animated content active, so animation runs on load without
    // needing a fling; it self-stops when nativeTick() returns 0 (nothing animating).
    private void ensureTicking() {
        if (!ticking) { ticking = true; postDelayed(this, mNextDelay); }
    }
    private void startFling() { ensureTicking(); }
    private void stopFling()  { removeCallbacks(this); ticking = false; }

    @Override
    protected void onDraw(Canvas canvas) {
        int w = getWidth(), h = getHeight();
        if (SHEEP_DEMO) {                        // ThreePascal walking-ram demo
            nativeSheepPaint(canvas, w, h, density);
            postInvalidateOnAnimation();         // next vsync (~60fps) — continuous walk
            return;
        }
        long t0 = SystemClock.uptimeMillis();
        nativePaint(canvas, w, h, density);      // hardware-canvas path
        // pace the next anim frame to the cost of this one, so a slow paint always
        // leaves the main thread time to service input/focus (never an ANR).
        long dt = SystemClock.uptimeMillis() - t0;
        mNextDelay = Math.max(FRAME_MS, Math.min(MAX_DELAY, dt));
        if (nativeAnimActive() != 0) ensureTicking();   // keep animating (adaptively paced)
        // autofocus: the engine parses on the first frame, so poll here (it
        // returns 1 exactly once, after an input[autofocus] has been focused)
        if (nativeWantsKeyboard() != 0) showKeyboard();
        // overlay/position native <video> players — off the draw pass (mutating
        // the view hierarchy during onDraw is unsafe), coalesced to one per frame
        removeCallbacks(videoSync);
        post(videoSync);
    }

    // --- native <video> overlays --------------------------------------------
    // Each <video> the engine lays out gets a sibling VideoView (with a
    // MediaController for play/pause/scrub), positioned over the poster box in
    // the parent FrameLayout and reused across frames; removed when the box goes.
    private final Map<String, VideoView> videoViews = new HashMap<>();
    private final Runnable videoSync = new VideoSync(this);

    // --- native <barcode-scanner> (Camera2 preview + ZXing) -----------------
    private Tina4Scanner scanner;
    private int scannerIndex = -1;

    private void syncScanner() {
        if (!(getParent() instanceof ViewGroup)) return;
        ViewGroup parent = (ViewGroup) getParent();
        int n = nativeEmbedCount();
        int found = -1; float[] r = null;
        for (int i = 0; i < n; i++) {
            if (nativeEmbedKind(i) == 2) { found = i; r = nativeEmbedRect(i); break; }
        }
        if (found < 0 || r == null || r.length < 4 || r[2] <= 0 || r[3] <= 0) {
            if (scanner != null) { parent.removeView(scanner.view); scanner.close(); scanner = null; scannerIndex = -1; }
            return;
        }
        scannerIndex = found;
        int x = Math.round(r[0] * density), y = Math.round(r[1] * density);
        int w = Math.round(r[2] * density), h = Math.round(r[3] * density);
        if (scanner == null) {
            final int idx = found;
            scanner = new Tina4Scanner(getContext(), nativeEmbedFormats(found), new Tina4Scanner.Callback() {
                public void onScan(String value, String format) {
                    nativeScanResult(scannerIndex, value, format);
                    invalidate();   // relayout to show result="#id"
                }
            });
            FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(w, h);
            lp.leftMargin = x; lp.topMargin = y;
            parent.addView(scanner.view, lp);
        } else {
            FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) scanner.view.getLayoutParams();
            lp.width = w; lp.height = h; lp.leftMargin = x; lp.topMargin = y;
            scanner.view.setLayoutParams(lp);
        }
        scanner.setTorch((nativeEmbedFlags(found) & 1) != 0);   // torch attribute → flash
    }

    // --- native <camera-view> (Camera2 preview, no decoder) -----------------
    private Tina4Camera camview;
    private String camFacing;

    private void syncCamera() {
        if (!(getParent() instanceof ViewGroup)) return;
        ViewGroup parent = (ViewGroup) getParent();
        int n = nativeEmbedCount();
        int found = -1; float[] r = null;
        for (int i = 0; i < n; i++) {
            if (nativeEmbedKind(i) == 4) { found = i; r = nativeEmbedRect(i); break; }
        }
        if (found < 0 || r == null || r.length < 4 || r[2] <= 0 || r[3] <= 0) {
            if (camview != null) { parent.removeView(camview.view); camview.close(); camview = null; camFacing = null; }
            return;
        }
        String facing = nativeEmbedFormats(found);   // engine puts `facing` here for kind 4
        if (facing == null || facing.isEmpty()) facing = "back";
        int x = Math.round(r[0] * density), y = Math.round(r[1] * density);
        int w = Math.round(r[2] * density), h = Math.round(r[3] * density);
        // a facing change restarts the session on the other lens
        if (camview != null && camFacing != null && !camFacing.equals(facing)) {
            parent.removeView(camview.view); camview.close(); camview = null;
        }
        if (camview == null) {
            camview = new Tina4Camera(getContext(), facing);
            camFacing = facing;
            FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(w, h);
            lp.leftMargin = x; lp.topMargin = y;
            parent.addView(camview.view, lp);
        } else {
            FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) camview.view.getLayoutParams();
            lp.width = w; lp.height = h; lp.leftMargin = x; lp.topMargin = y;
            camview.view.setLayoutParams(lp);
        }
    }

    /** MainActivity forwards the CAMERA grant here: the surface is already live,
     *  so open() must be re-triggered by hand — no further layout pass will do it. */
    public void onCameraGranted() {
        if (scanner != null) scanner.retryOpen();
        if (camview != null) camview.retryOpen();
    }

    private static final class VideoSync implements Runnable {
        private final Tina4View v;
        VideoSync(Tina4View v) { this.v = v; }
        public void run() { v.syncVideos(); v.syncScanner(); v.syncCamera(); }
    }

    // apply the <video> attributes once the media is prepared
    private static final class PreparedApply implements MediaPlayer.OnPreparedListener {
        private final VideoView v;
        private final boolean autoplay, loop, muted;
        PreparedApply(VideoView v, boolean autoplay, boolean loop, boolean muted) {
            this.v = v; this.autoplay = autoplay; this.loop = loop; this.muted = muted;
        }
        public void onPrepared(MediaPlayer mp) {
            mp.setLooping(loop);                                 // `loop`
            mp.setVolume(muted ? 0f : 1f, muted ? 0f : 1f);      // `muted`
            if (autoplay) v.start();                             // `autoplay`
            else v.seekTo(1);                                    // show first frame, paused
        }
    }

    private void syncVideos() {
        if (!(getParent() instanceof ViewGroup)) return;
        ViewGroup parent = (ViewGroup) getParent();
        int n = nativeEmbedCount();
        HashSet<String> live = new HashSet<>();
        for (int i = 0; i < n; i++) {
            if (nativeEmbedKind(i) >= 2) continue;   // video/audio only — not scanner/3d/camera/iframe
            String src = nativeEmbedSrc(i);
            float[] r = nativeEmbedRect(i);
            if (src == null || src.isEmpty() || r == null || r.length < 4
                || r[2] <= 0 || r[3] <= 0) continue;
            live.add(src);
            int x = Math.round(r[0] * density), y = Math.round(r[1] * density);
            int w = Math.round(r[2] * density), h = Math.round(r[3] * density);
            VideoView vv = videoViews.get(src);
            if (vv == null) {
                int flags = nativeEmbedFlags(i);   // 1 controls·2 autoplay·4 loop·8 muted
                boolean controls = (flags & 1) != 0, autoplay = (flags & 2) != 0,
                        loop = (flags & 4) != 0, muted = (flags & 8) != 0;
                vv = new VideoView(getContext());
                // a local file path (the <recorder> hands back a files-dir .m4a)
                // needs a file:// Uri; http(s)/other schemes parse directly
                vv.setVideoURI(src.startsWith("/")
                        ? Uri.fromFile(new java.io.File(src)) : Uri.parse(src));
                if (controls) {                                  // `controls`
                    MediaController mc = new MediaController(getContext());
                    mc.setAnchorView(vv);
                    vv.setMediaController(mc);
                }
                vv.setOnPreparedListener(new PreparedApply(vv, autoplay, loop, muted));
                FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(w, h);
                lp.leftMargin = x; lp.topMargin = y;
                parent.addView(vv, lp);
                videoViews.put(src, vv);
            } else {
                FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) vv.getLayoutParams();
                lp.width = w; lp.height = h; lp.leftMargin = x; lp.topMargin = y;
                vv.setLayoutParams(lp);
            }
        }
        // tear down players whose <video> is no longer laid out
        Iterator<Map.Entry<String, VideoView>> it = videoViews.entrySet().iterator();
        while (it.hasNext()) {
            Map.Entry<String, VideoView> e = it.next();
            if (!live.contains(e.getKey())) {
                VideoView vv = e.getValue();
                vv.stopPlayback();
                parent.removeView(vv);
                it.remove();
            }
        }
    }

    @Override
    public boolean onTouchEvent(MotionEvent e) {
        int action;
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN: action = 0; stopFling(); break;
            case MotionEvent.ACTION_UP:   action = 1; break;
            case MotionEvent.ACTION_MOVE: action = 2; break;
            default: return true;
        }
        int r = nativeTouch(action, e.getX(), e.getY());
        if (r == 1) showKeyboard();
        else if (r == 3) startFling();
        else if (r == 4) pickFile();
        else if (r == 5) captureCamera();
        else if (r == 6) startRecording();   // TINA_RECORD_START
        else if (r == 7) stopRecording();    // TINA_RECORD_STOP
        else if (r == 8) toggleAudio();      // TINA_AUDIO_TOGGLE
        // Deterministic keyboard rule: it is up only while a text field is
        // focused. Any touch that leaves nothing focused (checkbox, radio,
        // select, button, empty space) dismisses it — no stray pop-ups.
        if (r != 1 && nativeFocusKind() == 0) hideKeyboard();
        // MOVE events can arrive faster than the display refresh rate. Keep the
        // latest native scroll position, but render it once at the next vsync;
        // this avoids duplicate JNI paints during a fast drag.
        if (action == 2) postInvalidateOnAnimation();
        else invalidate();
        return true;
    }

    private void showKeyboard() {
        requestFocus();
        InputMethodManager imm =
            (InputMethodManager) getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
        if (imm != null) {
            imm.restartInput(this);   // configure the IME for the field just focused
            imm.showSoftInput(this, InputMethodManager.SHOW_IMPLICIT);
        }
        startCaret();   // begin blinking the input caret
    }

    private void hideKeyboard() {
        InputMethodManager imm =
            (InputMethodManager) getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
        if (imm != null) imm.hideSoftInputFromWindow(getWindowToken(), 0);
    }

    // launch the system document picker via the hosting Activity
    private void pickFile() {
        Context c = getContext();
        if (c instanceof MainActivity) ((MainActivity) c).pickFile(this);
    }

    // launch the camera capture intent via the hosting Activity
    private void captureCamera() {
        Context c = getContext();
        if (c instanceof MainActivity) ((MainActivity) c).captureCamera(this);
    }

    // --- soft-keyboard input: feed characters + backspace to the native side ---

    // Only claim to be a text editor while a text field is actually focused —
    // otherwise a tap on a checkbox/radio/button would raise the soft keyboard.
    @Override
    public boolean onCheckIsTextEditor() { return nativeFocusKind() != 0; }

    // hardware keys and injected key events (e.g. `adb shell input text`)
    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_DEL)   { nativeKey(8); invalidate(); return true; }
        if (keyCode == KeyEvent.KEYCODE_TAB)   { imeNext();  return true; }
        if (keyCode == KeyEvent.KEYCODE_ENTER) { imeEnter(); return true; }
        int u = event.getUnicodeChar();
        if (u != 0) { nativeKey(u); invalidate(); return true; }
        return super.onKeyDown(keyCode, event);
    }

    @Override
    public InputConnection onCreateInputConnection(EditorInfo outAttrs) {
        // NO_SUGGESTIONS stops predictive keyboards from using composing text
        // (which we don't track) — they commitText each character instead.
        int type = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
        if (nativeFocusKind() == 2) {
            // textarea: multi-line, Enter inserts a newline (no action button)
            type |= InputType.TYPE_TEXT_FLAG_MULTI_LINE;
            outAttrs.imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI
                | EditorInfo.IME_FLAG_NO_FULLSCREEN;
        } else {
            // single-line: the action button advances to the next field
            outAttrs.imeOptions = EditorInfo.IME_ACTION_NEXT
                | EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN;
        }
        outAttrs.inputType = type;
        return new KeyInput(this);
    }

    /** Named (not anonymous) so d8 stays happy; forwards IME text to nativeKey. */
    private static final class KeyInput extends BaseInputConnection {
        private final Tina4View view;
        KeyInput(Tina4View v) { super(v, false); this.view = v; }

        private int composing = 0;
        @Override
        public boolean commitText(CharSequence text, int newCursorPosition) {
            for (int i = 0; i < composing; i++) view.nativeKey(8);      // erase composing run
            composing = 0;
            for (int i = 0; i < text.length(); i++) view.nativeKey(text.charAt(i));
            view.invalidate();
            return true;
        }
        // fallback for keyboards that still compose: replace the previous
        // composing run, then re-emit the new text so each char lands
        @Override
        public boolean setComposingText(CharSequence text, int newCursorPosition) {
            for (int i = 0; i < composing; i++) view.nativeKey(8);      // erase old
            for (int i = 0; i < text.length(); i++) view.nativeKey(text.charAt(i));
            composing = text.length();
            view.invalidate();
            return true;
        }
        @Override
        public boolean finishComposingText() { composing = 0; return true; }
        @Override
        public boolean performEditorAction(int actionCode) {
            // A textarea always keeps Enter as a newline, even if the IME still
            // advertises a NEXT action from a stale input config.
            if (view.nativeFocusKind() == 2) { view.nativeKey(10); view.invalidate(); }
            else if (actionCode == EditorInfo.IME_ACTION_NEXT) view.imeNext();
            else view.imeDone();
            return true;
        }
        @Override
        public boolean deleteSurroundingText(int before, int after) {
            for (int i = 0; i < before; i++) view.nativeKey(8); // backspace
            view.invalidate();
            return true;
        }
        @Override
        public boolean sendKeyEvent(KeyEvent event) {
            if (event.getAction() == KeyEvent.ACTION_DOWN) {
                int code = event.getKeyCode();
                if (code == KeyEvent.KEYCODE_ENTER) { view.imeEnter(); return true; }
                if (code == KeyEvent.KEYCODE_TAB)   { view.imeNext();  return true; }
                if (code == KeyEvent.KEYCODE_DEL) {
                    view.nativeKey(8); view.invalidate(); return true;
                }
                int u = event.getUnicodeChar();
                if (u != 0) { view.nativeKey(u); view.invalidate(); return true; }
            }
            return super.sendKeyEvent(event);
        }
    }
}
