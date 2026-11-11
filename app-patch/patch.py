import re, sys, os, shutil

ROOT = sys.argv[1]
ORIG = sys.argv[2]  # where to save originals
X = "smali_classes3/com/shilapi/xcertplay/"

STUB_FALSE = "    .locals 1\n\n    const/4 v0, 0x0\n\n    return v0\n"
STUB_VOID = "    .locals 0\n\n    return-void\n"

# (file, method name+signature prefix, stub)
STUBS = [
    # Geely/ECARX speed sensor polling (every 250 ms) -> off
    (X + "EcarxWheelSpeed.smali", "present()Z", STUB_FALSE),
    (X + "EcarxWheelSpeed.smali", "start()V", STUB_VOID),
    # vehicle speed / battery sent to iPhone -> off
    (X + "hud/BydOutputSettings.smali", "wheelSpeedToIphoneActive(Landroid/content/Context;)Z", STUB_FALSE),
    (X + "hud/BydOutputSettings.smali", "batteryToIphoneActive(Landroid/content/Context;)Z", STUB_FALSE),
    # car location reporting, instrument-cluster streams -> off
    (X + "AirPlayPersistence.smali", "loadLocationReportingEnabled(Landroid/content/Context;)Z", STUB_FALSE),
    (X + "AirPlayPersistence.smali", "loadClusterMapEnabled(Landroid/content/Context;)Z", STUB_FALSE),
    (X + "AirPlayPersistence.smali", "loadAdbClusterEnabled(Landroid/content/Context;)Z", STUB_FALSE),
    (X + "AirPlayPersistence.smali", "loadLegacyClusterEnabled(Landroid/content/Context;)Z", STUB_FALSE),
    (X + "AirPlayPersistence.smali", "loadDiLink4ClusterRouteEnabled(Landroid/content/Context;)Z", STUB_FALSE),
    # ambient light: no PCM copy / FFT inside the music audio path
    (X + "media/AmbientMusicController.smali", "wantsPcm$shared(J)Z", STUB_FALSE),
    (X + "media/AmbientMusicController.smali", "wantsBands$shared(J)Z", STUB_FALSE),
]

touched = set()

def backup(rel):
    if rel in touched:
        return
    dst = os.path.join(ORIG, rel)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copy2(os.path.join(ROOT, rel), dst)
    touched.add(rel)

for rel, sig, stub in STUBS:
    p = os.path.join(ROOT, rel)
    s = open(p, encoding="utf-8").read()
    pat = re.compile(r"(^\.method [^\n]*? " + re.escape(sig) + r"\n)(.*?)(^\.end method)", re.M | re.S)
    m = list(pat.finditer(s))
    assert len(m) == 1, (rel, sig, len(m))
    header = m[0].group(1).replace("declared-synchronized ", "")
    backup(rel)
    s = s[: m[0].start()] + header + stub + m[0].group(3) + s[m[0].end():]
    open(p, "w", encoding="utf-8").write(s)
    print("stub", rel, sig)

# Default wireless music buffer 300 ms -> 1000 ms
rel = X + "AirPlayPersistence.smali"
p = os.path.join(ROOT, rel)
s = open(p, encoding="utf-8").read()
old = '    const-string p1, "media_buffer_ms"\n\n    const/16 v0, 0x12c\n'
assert s.count(old) == 1
s = s.replace(old, '    const-string p1, "media_buffer_ms"\n\n    const/16 v0, 0x3e8\n')
open(p, "w", encoding="utf-8").write(s)
print("default media_buffer_ms -> 1000")

# Manifest: disable home-screen navigation widget and exported map-embed service
rel = "AndroidManifest.xml"
backup(rel)
p = os.path.join(ROOT, rel)
s = open(p, encoding="utf-8").read()
for a, b in [
    ('<receiver android:exported="false" android:label="@string/navigation_widget_label" android:name="com.shilapi.xcertplay.NavigationWidget">',
     '<receiver android:enabled="false" android:exported="false" android:label="@string/navigation_widget_label" android:name="com.shilapi.xcertplay.NavigationWidget">'),
    ('<service android:exported="true" android:name="com.shilapi.xcertplay.MapEmbedService">',
     '<service android:enabled="false" android:exported="false" android:name="com.shilapi.xcertplay.MapEmbedService">'),
]:
    assert s.count(a) == 1, a
    s = s.replace(a, b)
open(p, "w", encoding="utf-8").write(s)
print("manifest patched")
print("FILES:", *sorted(touched), sep="\n")
