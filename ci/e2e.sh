#!/usr/bin/env bash
# Odak modu - gerçek Android emülatöründe uçtan uca stres testleri.
# Kullanım: bash ci/e2e.sh <debug-apk>
set -u
P=com.amertcakar.odak_modu
APK=${1:-build/app/outputs/flutter-apk/app-debug.apk}
OUT=e2e-out
mkdir -p "$OUT/shots"
REPORT="$OUT/rapor.md"
PASS=0
FAIL=0
N=0
echo "## Odak modu uçtan uca test raporu" > "$REPORT"

sh_() { adb shell "$@" 2>&1; }
shot() { adb exec-out screencap -p > "$OUT/shots/$1.png" 2>/dev/null || true; }
ok() { PASS=$((PASS + 1)); echo "- ✅ $1" | tee -a "$REPORT"; }
bad() { FAIL=$((FAIL + 1)); N=$((N + 1)); echo "- ❌ $1" | tee -a "$REPORT"; shot "hata_$N"; }
section() { echo "" | tee -a "$REPORT"; echo "### $1" | tee -a "$REPORT"; }

bc() { local act=$1; shift; adb shell am broadcast -f 0x20 -n "$P/.TestReceiver" -a "odak.$act" "$@" > /dev/null 2>&1; }
state() { bc T_STATE; adb logcat -d -s ODAKTEST:I 2>/dev/null | grep -o '{.*}' | tail -1; }
jget() { state | jq -r "$1" 2>/dev/null; }
start() { bc T_START --es cfg "'$1'"; sleep 1.5; }
top() { adb shell dumpsys activity activities 2>/dev/null | grep -m1 -E 'topResumedActivity|mResumedActivity' | tr -d '\r'; }
is_ours() { top | grep -q "$P/"; }
wake() { sh_ input keyevent KEYCODE_WAKEUP > /dev/null; sh_ wm dismiss-keyguard > /dev/null; }
open_settings() { sh_ am start -a android.settings.SETTINGS > /dev/null; }
post() { sh_ cmd notification post -t "Baslik" "$1" "metin" > /dev/null; }
REALPOST=0
# n adet bildirim: gerçek gönderilebiliyorsa kabuktan, değilse uygulamanın karar fonksiyonuyla
pushn() { local n=$1 tag=$2 i; if [ "$REALPOST" = 1 ]; then for i in $(seq 1 "$n"); do post "$tag$i"; done; else bc T_NOTIF --ei n "$n"; fi; }
nres() { bc T_NOTIF --ei n 1; adb logcat -d -s ODAKTEST:I 2>/dev/null | grep -o 'NOTIF {.*}' | tail -1; }

expect_ours() {
  local i
  for i in $(seq 1 10); do
    if is_ours; then ok "$1"; return 0; fi
    sleep 0.5
  done
  bad "$1 (öndeki: $(top))"
}
expect_top() { # $1 = desen, $2 = test adı
  local i
  for i in $(seq 1 8); do
    if top | grep -qiE "$1"; then ok "$2"; return 0; fi
    sleep 0.5
  done
  bad "$2 (öndeki: $(top))"
}
expect_eq() { # $1 ad, $2 gerçek, $3 beklenen
  if [ "$2" = "$3" ]; then ok "$1 ($2)"; else bad "$1: beklenen $3, gelen $2"; fi
}

CFG_BASE='"durMs":1800000,"breaks":true,"everyMs":600000,"blenMs":60000,"calls":true'

# ------------------------------------------------------------------ hazırlık
adb wait-for-device
adb root > /dev/null 2>&1; sleep 3; adb wait-for-device
adb logcat -G 16M > /dev/null 2>&1 || true
for k in window_animation_scale transition_animation_scale animator_duration_scale; do sh_ settings put global $k 0; done
sh_ settings put global auto_time 0 > /dev/null
sh_ svc power stayon true > /dev/null
sh_ locksettings set-disabled true > /dev/null
wake
adb install -r -g "$APK" | tail -1
sh_ cmd notification allow_listener "$P/$P.OdakNotificationService" > /dev/null
sh_ settings put secure enabled_accessibility_services "$P/$P.OdakAccessibilityService" > /dev/null
sh_ settings put secure accessibility_enabled 1 > /dev/null
sh_ am start -n "$P/.MainActivity" > /dev/null
sleep 12
shot ilk_acilis
bc T_RESET
sh_ input keyevent KEYCODE_HOME > /dev/null
sleep 2
# kabuğun bildirim gönderebilmesi için (Android 13+)
echo "izin: $(sh_ pm grant com.android.shell android.permission.POST_NOTIFICATIONS)"
echo "appops: $(sh_ cmd appops set com.android.shell POST_NOTIFICATION allow)"
sh_ dumpsys package com.android.shell | grep -i "POST_NOTIF" | head -3
DIALER=$(sh_ cmd package resolve-activity --brief -a android.intent.action.DIAL | tail -1 | tr -d '\r')
echo "Arama uygulaması: $DIALER"

section "Kurulum"
PO=$(sh_ cmd notification post -t Deneme kurulumtag metin)
sleep 1
if sh_ dumpsys notification --noredact | grep -q "kurulumtag"; then echo "Gerçek test bildirimi gönderilebiliyor"; REALPOST=1; else
  REALPOST=0
  echo "- ℹ️ Emülatörde kabuktan gerçek bildirim gönderilemiyor; bildirim kuralları uygulamanın kendi karar fonksiyonu üzerinden test ediliyor" | tee -a "$REPORT"
  echo "--- tanı ---"; sh_ dumpsys notification --noredact | grep -iE "shell|NotificationRecord" | head -20
  adb logcat -d | grep -iE "notification|shell" | grep -iE "denied|block|not allowed|suppress|fail" | tail -20
fi
sh_ cmd notification cancel kurulumtag > /dev/null 2>&1
if sh_ dumpsys accessibility | grep -q "OdakAccessibilityService"; then ok "Erişilebilirlik servisi bağlı"; else bad "Erişilebilirlik servisi bağlı değil"; fi
if sh_ dumpsys notification | grep -q "OdakNotificationService"; then ok "Bildirim dinleyici bağlı"; else bad "Bildirim dinleyici bağlı değil"; fi
expect_eq "Başlangıçta oturum yok" "$(jget .active)" "false"

# ------------------------------------------------------------------ engelleme
section "Engelleme"
start "{\"mode\":\"full\",\"sel\":[\"com.android.settings\",\"com.android.shell\"],$CFG_BASE,\"lockHome\":true}"
expect_eq "Oturum başladı" "$(jget .active)" "true"
open_settings
expect_ours "Kilitli uygulama (Ayarlar) açılınca sayaç öne gelir"
shot kilitli_acilis
B=$(jget .blocked)
if [ "${B:-0}" -ge 1 ] 2>/dev/null; then ok "Engellenen açılış sayıldı ($B)"; else bad "Engellenen açılış sayılmadı ($B)"; fi
sh_ input keyevent KEYCODE_HOME > /dev/null
expect_ours "Ana ekran tuşu sayaca döndürür"
sh_ input keyevent KEYCODE_APP_SWITCH > /dev/null
sleep 1
expect_ours "Son uygulamalar tuşu sayaca döndürür"
if echo "$DIALER" | grep -q "/"; then
  sh_ am start -a android.intent.action.DIAL > /dev/null
  sleep 2.5
  expect_top "dialer|telecom|contacts|${DIALER%%/*}" "Telefon (arama ekranı) oturumda açık kalır"
else
  echo "- ⏭️ Emülatörde arama uygulaması yok, telefon testi atlandı" | tee -a "$REPORT"
fi
shot telefon_acik
sh_ input keyevent KEYCODE_HOME > /dev/null
expect_ours "Telefondan sonra ana ekran yine kilitli"

# ------------------------------------------------------------------ ayar koruması
section "Kapatma girişimleri"
start "{\"mode\":\"full\",\"sel\":[\"com.android.shell\"],$CFG_BASE,\"lockHome\":false}"
open_settings
sleep 2.5
expect_top "settings" "Kilitli olmayan Ayarlar açılır (lockHome kapalı)"
sh_ am start -a android.settings.APPLICATION_DETAILS_SETTINGS -d "package:$P" > /dev/null
expect_ours "Odak modu'nun uygulama bilgisi sayfası (durdur/kaldır) açılmaz"
sh_ am start -a android.settings.ACCESSIBILITY_SETTINGS > /dev/null
expect_ours "Erişilebilirlik ayarlarından kapatma engellenir"
sh_ am start -a android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS > /dev/null
expect_ours "Bildirim erişimi ayarından kapatma engellenir"
sh_ input keyevent KEYCODE_HOME > /dev/null
sleep 2.5
expect_top "launcher|nexus|home" "lockHome kapalıyken ana ekran açılır"

# ------------------------------------------------------------------ bildirimler
section "Bildirimler (tam engel)"
start "{\"mode\":\"full\",\"sel\":[\"com.android.settings\",\"com.android.shell\"],$CFG_BASE,\"lockHome\":true}"
pushn 3 odaktag
sleep 2
expect_eq "3 bildirim saklandı" "$(jget .queued)" "3"
if [ "$REALPOST" = 1 ]; then
  C=$(sh_ dumpsys notification --noredact | grep -c "odaktag")
  expect_eq "Saklanan bildirimler ekranda görünmüyor" "$C" "0"
fi
SECONDS=0
if [ "$REALPOST" = 1 ]; then
  adb shell 'for i in $(seq 1 300); do cmd notification post -t Stres s$i x$i > /dev/null; done'
else
  bc T_NOTIF --ei n 300
fi
sleep 4
ok "300 bildirim fırtınası ${SECONDS} sn'de gönderildi"
expect_eq "Kuyruk sınırı (200) aşılmıyor" "$(jget .queued)" "200"
if adb shell pidof "$P" > /dev/null; then ok "Bildirim fırtınasından sonra uygulama ayakta"; else bad "Uygulama çöktü (bildirim fırtınası)"; fi

section "Mola"
bc T_BREAK; sleep 1.5
expect_eq "Mola başladı" "$(jget .inBreak)" "true"
expect_eq "Molada saklananlar teslim edildi" "$(jget .queued)" "0"
D=$(sh_ dumpsys notification --noredact | grep -c "odak_msgs")
if [ "$D" -ge 1 ]; then ok "Özet bildirim geldi"; else bad "Özet bildirim gelmedi"; fi
NR=$(nres)
if echo "$NR" | grep -q "PASS=1"; then ok "Molada bildirimler normal düşer ($NR)"; else bad "Molada bildirim tutuldu ($NR)"; fi
open_settings; sleep 2.5
expect_top "settings" "Molada kilitli uygulama açılır"
bc T_ADV --el ms 70000
expect_ours "Mola bitince açık olan kilitli uygulama yeniden kapanır"
expect_eq "Mola bitti" "$(jget .inBreak)" "false"
bc T_ADV --el ms 1250000; sleep 1
CR=$(jget .credits)
if [ "${CR:-0}" -ge 1 ] 2>/dev/null; then ok "Odaklandıkça mola hakkı birikiyor ($CR)"; else bad "Mola hakkı birikmedi ($CR)"; fi

section "Sadece bildirim modu"
start "{\"mode\":\"notif\",\"sel\":[\"com.android.shell\"],$CFG_BASE,\"lockHome\":true}"
pushn 5 mirtag
sleep 2.5
expect_eq "5 bildirim yanıtsız kopya olarak gösterildi" "$(jget .mirrored)" "5"
expect_eq "Kuyruğa bir şey girmedi" "$(jget .queued)" "0"
if [ "$REALPOST" = 1 ]; then
  C=$(sh_ dumpsys notification --noredact | grep -c "mirtag")
  expect_eq "Orijinal (yanıtlanabilir) bildirimler kaldırıldı" "$C" "0"
fi
NR=$(bc T_NOTIF --ei n 1 --ez ongoing true; adb logcat -d -s ODAKTEST:I | grep -o 'NOTIF {.*}' | tail -1)
if echo "$NR" | grep -q "PASS=1"; then ok "Süren (müzik vb.) bildirimlere dokunulmuyor"; else bad "Süren bildirim tutuldu ($NR)"; fi
NR=$(bc T_NOTIF --ei n 1 --ez call true; adb logcat -d -s ODAKTEST:I | grep -o 'NOTIF {.*}' | tail -1)
if echo "$NR" | grep -q "PASS=1"; then ok "İzinli uygulama araması geçiyor"; else bad "Uygulama araması engellendi ($NR)"; fi
M=$(sh_ dumpsys notification --noredact | grep -c "pkg=$P")
if [ "$M" -ge 5 ]; then ok "Kopyalar Odak modu adına görünüyor ($M)"; else bad "Kopyalar görünmüyor ($M)"; fi

# ------------------------------------------------------------------ izin süresi
section "Oturum içi izin süresi"
start "{\"mode\":\"full\",\"sel\":[\"com.android.settings\"],\"allowMs\":{\"com.android.settings\":6000},$CFG_BASE,\"lockHome\":true}"
open_settings; sleep 2
expect_top "settings" "İzin süresi varken kilitli uygulama açılır"
sleep 8
expect_ours "İzin süresi bitince uygulama kapanır"
expect_eq "Kalan izin sıfır" "$(jget '.allow["com.android.settings"]')" "0"

# ------------------------------------------------------------------ hile denemeleri
section "Hile denemeleri"
start "{\"mode\":\"full\",\"sel\":[\"com.android.settings\"],$CFG_BASE,\"lockHome\":true}"
R1=$(jget .remainingMs)
T=$(adb shell date +%s | tr -d '\r')
sh_ date -u "$(date -u -d "@$((T + 3 * 3600))" +%m%d%H%M%Y.%S)" > /dev/null
sleep 2
R2=$(jget .remainingMs)
A=$(jget .active)
if [ "$A" = "true" ] && [ "${R2:-0}" -gt $((R1 - 60000)) ]; then ok "Saati 3 saat ileri almak oturumu bitirmiyor ($R1 → $R2 ms)"; else bad "Saat ileri alınınca oturum etkilendi ($R1 → $R2, aktif=$A)"; fi
T=$(adb shell date +%s | tr -d '\r')
sh_ date -u "$(date -u -d "@$((T - 6 * 3600))" +%m%d%H%M%Y.%S)" > /dev/null
sleep 2
R3=$(jget .remainingMs)
if [ "${R3:-0}" -le "${R2:-0}" ] && [ "${R3:-0}" -gt $((R2 - 60000)) ]; then ok "Saati geri almak süreyi uzatmıyor/bozmuyor ($R2 → $R3 ms)"; else bad "Saat geri alınınca süre bozuldu ($R2 → $R3)"; fi
sh_ date -u "$(date -u +%m%d%H%M%Y.%S)" > /dev/null

PID=$(adb shell pidof "$P" | tr -d '\r')
sh_ kill -9 "$PID" > /dev/null
sleep 6
open_settings
expect_ours "Uygulama süreci öldürülse de engelleme devam eder"
expect_eq "Süreç öldürülünce oturum kaybolmaz" "$(jget .active)" "true"

for i in $(seq 1 40); do open_settings; sleep 0.15; sh_ input keyevent KEYCODE_HOME > /dev/null; done
sleep 2
expect_ours "40 kez art arda açma/ana ekran fırtınasında kilit tutuyor"
if adb shell pidof "$P" > /dev/null; then ok "Fırtına sonrası uygulama ayakta"; else bad "Fırtınada uygulama çöktü"; fi

sh_ am start -a android.intent.action.DIAL > /dev/null; sleep 1.5
sh_ input keyevent KEYCODE_SLEEP > /dev/null; sleep 2
wake; sleep 3
expect_ours "Telefon kilidi açılınca sayaç karşılar"
shot kilit_acilisi

# ------------------------------------------------------------------ süre sonu
section "Oturum sonu"
bc T_ADV --el ms 99999999; sleep 1.5
expect_eq "Süre dolunca oturum biter" "$(jget .active)" "false"
open_settings; sleep 2.5
expect_top "settings" "Oturum bitince her şey açık"
sh_ input keyevent KEYCODE_HOME > /dev/null; sleep 2
expect_top "launcher|nexus|home" "Oturum bitince ana ekran açık"

# ------------------------------------------------------------------ yeniden başlatma
section "Yeniden başlatma"
start "{\"mode\":\"full\",\"sel\":[\"com.android.settings\"],$CFG_BASE,\"lockHome\":true}"
sleep 2
adb reboot
timeout 300 adb wait-for-device
for i in $(seq 1 90); do [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = "1" ] && break; sleep 2; done
adb root > /dev/null 2>&1; sleep 3; adb wait-for-device
wake; sleep 15
expect_eq "Telefon yeniden başlayınca oturum devam ediyor" "$(jget .active)" "true"
open_settings
expect_ours "Yeniden başlatma sonrası engelleme çalışıyor"
bc T_END

# ------------------------------------------------------------------ çökme taraması
section "Çökme / donma taraması"
adb logcat -d -b crash > "$OUT/crash.txt" 2>/dev/null || true
adb logcat -d > "$OUT/logcat.txt" 2>/dev/null || true
if grep -q "$P" "$OUT/crash.txt"; then bad "Çökme kaydı var (crash.txt)"; else ok "Hiç çökme yok"; fi
if grep -qE "ANR in $P" "$OUT/logcat.txt"; then bad "Donma (ANR) kaydı var"; else ok "Hiç donma (ANR) yok"; fi

echo "" | tee -a "$REPORT"
echo "**Sonuç: $PASS geçti, $FAIL kaldı**" | tee -a "$REPORT"
[ -n "${GITHUB_STEP_SUMMARY:-}" ] && cat "$REPORT" >> "$GITHUB_STEP_SUMMARY"
[ "$FAIL" -eq 0 ]
