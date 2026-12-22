package app.muzn.ui

import app.muzn.notify.Alerts
import androidx.compose.ui.platform.LocalContext
import androidx.compose.runtime.setValue
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.remember
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.getValue
import androidx.compose.foundation.ScrollState
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.muzn.data.Settings
import app.muzn.data.Store

/** Alerts you choose, the morning brief, and sources. [askNotify] asks for permission, then calls back with the result. */
@Composable
fun SettingsScreen(onClose: () -> Unit, onDesk: () -> Unit = {}, askNotify: ((Boolean) -> Unit) -> Unit) {
    val s = Store.settings
    val ctx = LocalContext.current
    fun set(n: Settings) = Store.updateSettings(n)
    var page by rememberSaveable { mutableStateOf((ctx as android.app.Activity).intent.getStringExtra("page") ?: "") }
    var note by remember { mutableStateOf("") }
    val scroll = remember(page) { ScrollState(0) }
    BackHandler { if (page.isEmpty()) onClose() else page = "" }
    val version = remember { runCatching { ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName }.getOrNull().orEmpty() }
    val export = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { u ->
        if (u != null) note = if (runCatching { ctx.contentResolver.openOutputStream(u)!!.use { it.write(Store.backup().toByteArray()) } }.isSuccess) "حُفظت النسخة الاحتياطية." else "تعذّر حفظ الملف."
    }
    val import = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { u ->
        if (u != null) {
            val text = runCatching { ctx.contentResolver.openInputStream(u)!!.use { String(it.readBytes(), Charsets.UTF_8) } }.getOrDefault("")
            note = if (Store.restore(text)) "تمت استعادة مدنك وإعداداتك ومواعيدك." else "هذا الملف ليس نسخة احتياطية من مُزن على أندرويد."
        }
    }
    val titles = mapOf("alerts" to "التنبيهات", "display" to "العرض", "cards" to "بطاقات «الآن»", "sources" to "المصادر")
    Column(Modifier.fillMaxSize().background(T.bg).verticalScroll(scroll).statusBarsPadding().padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (page.isNotEmpty()) IconCircle(Ico.back, "رجوع") { page = "" }
            Txt(titles[page] ?: "الإعدادات", 26, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            IconCircle(Ico.close, "إغلاق", onClose)
        }
        when (page) {
            "alerts" -> {
                Card {
                    CardTitle("التنبيهات")
                    Toggle("تنبيهات الطقس", s.alerts) { on -> if (on) askNotify { ok -> set(Store.settings.copy(alerts = ok)) } else set(s.copy(alerts = false)) }
                    if (s.alerts) {
                        Toggle("مطر قادم", s.rain) { set(s.copy(rain = it)) }
                        Toggle("برق", s.lightning) { set(s.copy(lightning = it)) }
                        if (s.lightning) {
                            val kms = listOf(10, 25, 50)
                            Txt("مسافة تنبيه البرق", 13, T.text2)
                            Segmented(kms.map { "$it كم" }, kms.indexOf(s.lightningAlertKm).coerceAtLeast(0)) { set(s.copy(lightningAlertKm = kms[it])) }
                        }
                        Toggle("غبار", s.dust) { set(s.copy(dust = it)) }
                        Toggle("صقيع", s.frost) { set(s.copy(frost = it)) }
                        Toggle("ضباب", s.fog) { set(s.copy(fog = it)) }
                        Toggle("الإنذارات الرسمية (المركز الوطني)", s.warnings) { set(s.copy(warnings = it)) }
                        Toggle("عاصفة رعدية تتجه نحوي", s.stormAlerts) { set(s.copy(stormAlerts = it)) }
                        Toggle("هبوط سريع في الضغط", s.pressureAlert) { set(s.copy(pressureAlert = it)) }
                        Toggle("تغيّر اتفاق النماذج على المطر", s.modelAlerts) { set(s.copy(modelAlerts = it)) }
                        Toggle("كل أماكني المحفوظة (حتى ٥)", s.allSaved) { set(s.copy(allSaved = it)) }
                        Stepper("حرارة من ${s.heat.toInt()}°", { set(s.copy(heat = (s.heat - 1).coerceAtLeast(35.0))) }, { set(s.copy(heat = (s.heat + 1).coerceAtMost(52.0))) })
                        Stepper("رياح من ${s.gust.toInt()} كم/س", { set(s.copy(gust = (s.gust - 5).coerceAtLeast(30.0))) }, { set(s.copy(gust = (s.gust + 5).coerceAtMost(90.0))) })
                    }
                    Txt(if (s.allSaved) "للمكان المختار وأماكنك المحفوظة (حتى ٥). يفحص التطبيق التوقع كل نصف ساعة، ولا يكرر التنبيه نفسه في اليوم."
                    else "لموقعك المختار: ${Store.selected.name}. يفحص التطبيق التوقع كل نصف ساعة، ولا يكرر التنبيه نفسه في اليوم.", 12, T.text2)
                }
                Card {
                    CardTitle("ساعات الهدوء")
                    Toggle("لا تنبيهات في هذه الساعات", s.quiet) { set(s.copy(quiet = it)) }
                    if (s.quiet) {
                        Stepper("من ${hourText(s.quietFrom)}", { set(s.copy(quietFrom = (s.quietFrom + 23) % 24)) }, { set(s.copy(quietFrom = (s.quietFrom + 1) % 24)) })
                        Stepper("إلى ${hourText(s.quietTo)}", { set(s.copy(quietTo = (s.quietTo + 23) % 24)) }, { set(s.copy(quietTo = (s.quietTo + 1) % 24)) })
                    }
                    Txt("لا يصل فيها إلا الإنذار الرسمي الأحمر. الملخص اليومي يصل في وقته.", 12, T.text2)
                }
                Card {
                    CardTitle("الملخص اليومي")
                    Toggle("ملخص الصباح", s.brief) { on -> if (on) askNotify { ok -> set(Store.settings.copy(brief = ok)) } else set(s.copy(brief = false)) }
                    if (s.brief) Stepper("الساعة ${s.briefHour}:00 ص", { set(s.copy(briefHour = (s.briefHour - 1).coerceAtLeast(5))) }, { set(s.copy(briefHour = (s.briefHour + 1).coerceAtMost(10))) })
                    Toggle("ملخص المساء لطقس الغد", s.evening) { on -> if (on) askNotify { ok -> set(Store.settings.copy(evening = ok)) } else set(s.copy(evening = false)) }
                    if (s.evening) Stepper("الساعة ${if (s.eveningHour > 12) s.eveningHour - 12 else s.eveningHour}:00 م", { set(s.copy(eveningHour = (s.eveningHour - 1).coerceAtLeast(17))) }, { set(s.copy(eveningHour = (s.eveningHour + 1).coerceAtMost(23))) })
                    Txt("جملة واحدة: العظمى والصغرى، والمقارنة بالمعتاد، والمطر والغبار والرياح. ملخص الصباح لليوم وملخص المساء للغد.", 12, T.text2)
                }
                Card {
                    CardTitle("إشعارات ثابتة")
                    Toggle("عدّاد المطر المباشر", s.liveRain) { on -> if (on) askNotify { ok -> set(Store.settings.copy(liveRain = ok)) } else set(s.copy(liveRain = false)) }
                    Toggle("الطقس الآن في شريط الإشعارات", s.ongoingWeather) { on -> if (on) askNotify { ok -> set(Store.settings.copy(ongoingWeather = ok)) } else set(s.copy(ongoingWeather = false)) }
                    Txt("عدّاد المطر يظهر حين يُتوقع مطر خلال ساعتين ويعدّ تنازلياً حتى بدايته أو نهايته، وفي أندرويد 16 يظهر في أعلى الشاشة. يتبع المكان المختار.", 12, T.text2)
                }
                Card {
                    Link2("جرّب التنبيه") {
                        askNotify { ok ->
                            note = if (ok && Alerts.canNotify(ctx)) { Alerts.post(ctx, 99, "تنبيه تجريبي من مُزن", "التنبيهات تصل إلى هذا الجوال."); "أُرسل التنبيه التجريبي." }
                            else "التنبيهات غير مسموحة لمُزن. اسمح بها من إعدادات الجوال ثم جرّب مرة أخرى."
                        }
                    }
                }
            }
            "display" -> {
                Card {
                    CardTitle("العرض")
                    Txt("الطاقة الشمسية: قدرة ألواحك", 13, T.text2)
                    val kw = listOf(0.0, 3.0, 5.0, 10.0, 15.0)
                    Segmented(listOf("لا يوجد", "3 ك.و", "5 ك.و", "10 ك.و", "15 ك.و"), kw.indexOf(s.solarKWp).coerceAtLeast(0)) { set(s.copy(solarKWp = kw[it])) }
                    Toggle("خلفية تتبع الوقت والطقس", s.skyAuto) { set(s.copy(skyAuto = it)) }
                    Toggle("سماء متحركة في البطاقة الرئيسية", s.animatedSky) { set(s.copy(animatedSky = it)) }
                    Toggle("أرقام غربية في التواريخ (123)", s.westernDigits) { set(s.copy(westernDigits = it)) }
                    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(role = Role.Button, onClick = onDesk), verticalAlignment = Alignment.CenterVertically) {
                        Txt("وضع الشاشة", 15, T.accentText, FontWeight.Medium, Modifier.weight(1f))
                        Txt("‹", 18, T.text2)
                    }
                    Txt("لوحة كبيرة تبقى مضاءة على الجهاز اللوحي أو الهاتف المثبّت. أداة «٥ أيام» متاحة في الشاشة الرئيسية.", 12, T.text2)
                }
            }
            "cards" -> CardsOrderCard()
            "sources" -> {
                Card {
                    CardTitle("المصادر")
                    listOf("التوقعات والنماذج" to "Open-Meteo", "الغبار" to "Copernicus CAMS", "الاحتمالات" to "ECMWF · AIFS · WeatherNext 2 · GEFS · AIGEFS · ICON · GEM · UKMO", "المعدلات" to "ERA5 منذ 1991",
                        "المحطات" to "aviationweather.gov", "الرادار" to "RainViewer", "الأقمار الصناعية والعواصف" to "EUMETSAT (H63 · RDT)", "الإنذارات" to "المركز الوطني للأرصاد · CAP",
                        "مواقيت الصلاة" to "أم القرى (محسوبة على الجهاز)", "الأعاصير" to "GDACS", "الأسابيع القادمة" to "ECMWF الموسمي", "البحر" to "Open-Meteo Marine",
                        "الأودية" to "OpenStreetMap", "الخريطة" to "Esri · © OpenStreetMap", "الطريق" to "OSRM · OpenStreetMap",
                        "المد والجزر" to "Open-Meteo Marine", "البرق القريب" to "EUMETSAT (MTG-LI)", "الرقم القياسي" to "ERA5 منذ 1996").forEach { (k, v) ->
                        Row(Modifier.fillMaxWidth()) { Txt(k, 13, modifier = Modifier.weight(1f)); Txt(v, 13, T.text2) }
                    }
                }
            }
            else -> {
                Card { titles.filterKeys { it != "sources" }.forEach { (k, v) -> Link2(v, if (k == "alerts") (if (s.alerts) "مفعّلة" else "متوقفة") else "") { note = ""; page = k } } }
                Card {
                    CardTitle("النسخة الاحتياطية")
                    Link2("حفظ نسخة احتياطية") { runCatching { export.launch("Muzn-backup.json") } }
                    Link2("استعادة نسخة") { runCatching { import.launch(arrayOf("application/json", "application/octet-stream", "text/plain")) } }
                    Txt("ملف فيه مدنك وإعداداتك ومواعيدك. احفظه قبل حذف التطبيق، ثم استعده بعد التثبيت.", 12, T.text2)
                }
                Card { Link2("المصادر") { note = ""; page = "sources" } }
                Txt("مُزن $version · تطبيق طقس شخصي. التوقعات للاستئناس، وفي الحالات الخطرة اتبع تعليمات المركز الوطني للأرصاد والدفاع المدني.", 12, T.text2, modifier = Modifier.padding(bottom = 30.dp))
            }
        }
        if (note.isNotEmpty()) Card { Txt(note, 14, weight = FontWeight.Medium) }
    }
}

private fun hourText(h: Int) = "${if (h % 12 == 0) 12 else h % 12} ${if (h < 12) "ص" else "م"}"

@Composable
private fun Link2(title: String, value: String = "", onClick: () -> Unit) = Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(role = Role.Button, onClick = onClick),
    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    Txt(title, 15, weight = FontWeight.Medium, modifier = Modifier.weight(1f))
    if (value.isNotEmpty()) Txt(value, 13, T.text2)
    Txt("‹", 18, T.text2)
}

@Composable
private fun Toggle(label: String, on: Boolean, onChange: (Boolean) -> Unit) = Row(Modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically) {
    Txt(label, 15, modifier = Modifier.weight(1f))
    Switch(on, onChange, colors = SwitchDefaults.colors(checkedTrackColor = T.accent, checkedThumbColor = Color.White))
}

@Composable
private fun Stepper(label: String, minus: () -> Unit, plus: () -> Unit) = Row(Modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    Txt(label, 15, modifier = Modifier.weight(1f))
    listOf("−" to minus, "+" to plus).forEach { (t, f) ->
        Txt(t, 18, T.text, FontWeight.SemiBold, Modifier.size(40.dp).clip(CircleShape).background(T.card2).clickable(role = Role.Button, onClick = f).padding(top = 6.dp))
    }
}
