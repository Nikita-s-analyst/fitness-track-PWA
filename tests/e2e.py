"""E2E-проверка юз-кейсов трекера. Каждый кейс — в чистом браузерном контексте (пустая IndexedDB)."""
import asyncio, json, sys, os, traceback
from playwright.async_api import async_playwright

URL = "http://localhost:8765/"
RESULTS = []

DB = "(async()=>{const D=await import('./js/db.js');return D;})()"

class Ctx:
    def __init__(self, pg): self.pg = pg; self.errors = []
    async def wait(self, ms=350): await self.pg.wait_for_timeout(ms)
    async def click(self, sel, ms=350):
        await self.pg.click(sel); await self.wait(ms)
    async def js(self, body):
        return await self.pg.evaluate(f"(async()=>{{const D=await import('./js/db.js');{body}}})()")
    async def toast(self):
        return (await self.pg.text_content("#toast")).strip() if await self.pg.is_visible("#toast.on") else ""
    async def count(self, sel): return await self.pg.locator(sel).count()
    async def sheet_ok(self): await self.click('[data-act="sheet-ok"]', 450)
    async def start_tpl(self, idx=0):
        await self.pg.locator('[data-act="start"]').nth(idx).click(); await self.wait(500)

def check(name, cond, detail=""):
    if not cond: raise AssertionError(f"{name}: {detail}")

async def run_case(p, title, fn, offline_ok=False):
    b = await p.chromium.launch()
    ctx = await b.new_context(**p.devices["iPhone 14 Pro"], reduced_motion=os.environ.get("MOTION","reduce"))
    pg = await ctx.new_page()
    c = Ctx(pg)
    pg.on("pageerror", lambda e: c.errors.append(str(e)))
    pg.on("console", lambda m: c.errors.append(m.text) if m.type == "error" else None)
    try:
        await pg.goto(URL); await pg.wait_for_selector(".tpl", timeout=8000); await c.wait(300)
        await fn(c, ctx)
        check("console", not c.errors, "; ".join(c.errors))
        RESULTS.append((title, "OK", ""))
    except Exception as e:
        RESULTS.append((title, "FAIL", f"{e}"[:400]))
        await pg.screenshot(path=f"/home/claude/shots/fail-{len(RESULTS)}.png")
    finally:
        await b.close()

# ---------------- кейсы ----------------
async def first_launch(c, ctx):
    n = await c.js("return {t:await D.db.templates.count(), w:await D.db.workouts.count(), ex:await D.db.exercises.count()}")
    check("seed", n["t"] == 3 and n["w"] > 10 and n["ex"] >= 30, n)
    check("3 карточки", await c.count(".tpl") == 3)
    # повторный запуск не дублирует сид
    await c.pg.reload(); await c.wait(1200)
    n2 = await c.js("return {t:await D.db.templates.count(), w:await D.db.workouts.count()}")
    check("нет дублей после перезагрузки", n2 == {"t": 3, "w": n["w"]}, n2)

async def template_create(c, ctx):
    await c.click('[data-act="tpl-new"]')
    await c.click('[data-act="tpl-save"]'); check("пустое имя", "назван" in (await c.toast()).lower(), await c.toast())
    await c.pg.fill("#tpl-name", "Руки"); await c.click('[data-act="tpl-save"]')
    check("без упражнений", "упражнен" in (await c.toast()).lower(), await c.toast())
    for q in ["Подъём штанги", "Разгибания с канатом вниз"]:
        await c.click('[data-act="pick"]'); await c.pg.fill("#pk-q", q); await c.wait(300)
        await c.pg.locator('[data-act="pk-add"]').first.click(); await c.wait(400)
    check("2 упражнения", await c.count(".te") == 2)
    # дубль не добавляется
    await c.click('[data-act="pick"]'); await c.pg.fill("#pk-q", "Подъём штанги"); await c.wait(300)
    await c.pg.locator('[data-act="pk-add"]').first.click(); await c.wait(400)
    check("дубль не добавлен", await c.count(".te") == 2)
    # min > max
    await c.pg.fill('[data-te="0.repMin"]', "15"); await c.pg.fill('[data-te="0.repMax"]', "10")
    await c.click('[data-act="tpl-save"]'); check("min>max", "больше" in (await c.toast()), await c.toast())
    await c.pg.fill('[data-te="0.repMin"]', "8"); await c.pg.fill('[data-te="0.sets"]', "4")
    # порядок: второе вверх
    await c.click('[data-act="te-up"][data-i="1"]')
    first = await c.pg.locator(".te .te-name").first.text_content()
    check("перестановка", "Разгибания" in first, first)
    # имя не должно теряться после перерисовки
    check("имя сохранилось", await c.pg.input_value("#tpl-name") == "Руки", await c.pg.input_value("#tpl-name"))
    await c.click('[data-act="tpl-save"]', 600)
    check("4 карточки", await c.count(".tpl") == 4)
    t = await c.js("const t=(await D.getTemplates()).find(x=>x.name==='Руки');return t.exercises.map(x=>[x.position,x.sets,x.repMin,x.repMax])")
    check("данные шаблона", t[1][1:] == [4, 8, 10] and t[0][0] == 0, t)

async def template_edit_delete(c, ctx):
    await c.pg.locator('[data-act="tpl-edit"]').first.click(); await c.wait()
    await c.click('[data-act="sheet-pick"][data-v="edit"]', 500)
    await c.pg.fill("#tpl-name", "День A (изм)")
    await c.click('[data-act="te-rm"][data-i="0"]')
    check("имя не сбросилось после удаления строки", await c.pg.input_value("#tpl-name") == "День A (изм)", await c.pg.input_value("#tpl-name"))
    await c.click('[data-act="tpl-save"]', 600)
    names = await c.pg.locator(".tpl-name").all_text_contents()
    check("переименован", "День A (изм)" in names, names)
    wcount = await c.js("return await D.db.workouts.count()")
    await c.pg.locator('[data-act="tpl-edit"]').first.click(); await c.wait()
    await c.click('[data-act="sheet-pick"][data-v="edit"]', 500)
    await c.click('[data-act="tpl-delete"]'); await c.sheet_ok(); await c.wait(400)
    check("удалён", await c.count(".tpl") == 2)
    check("история на месте", await c.js("return await D.db.workouts.count()") == wcount)

async def workout_flow(c, ctx):
    await c.start_tpl(0)
    check("экран тренировки", await c.count(".ex") == 7)
    check("таб-бар скрыт", "hidden" in (await c.pg.get_attribute("#tabbar", "class")))
    # прошлый результат = последняя завершённая тренировка с этим упражнением
    exp = await c.js("""const e=(await D.db.exercises.toArray()).find(x=>x.name==='Жим гантелей лёжа');
      const p=await D.previousSets(e.id,-1);return p.sets.map(s=>[s.weight,s.reps])""")
    prev = await c.pg.locator(".ex").first.locator(".prev").all_text_contents()
    check("колонка прошлый", prev[0].replace(" ", "").startswith(str(exp[0][0]).replace(".", ",")), (prev, exp))
    # ✓ на пустых полях подставляет прошлый раз
    await c.click('.ex >> nth=0 >> [data-act="toggle-set"] >> nth=0')
    s = await c.js("const w=await D.getActiveWorkout();return (await D.db.sets.where('workoutId').equals(w.id).toArray()).filter(s=>s.done).map(s=>[s.weight,s.reps])")
    check("подставлено из прошлого", s == [exp[0]], (s, exp[0]))
    # ручной ввод с запятой
    row = c.pg.locator(".ex >> nth=0 >> .set >> nth=1")
    await row.locator('[data-f="weight"]').fill("27,5"); await row.locator('[data-f="reps"]').fill("8")
    await c.click('.ex >> nth=0 >> [data-act="toggle-set"] >> nth=1')
    s = await c.js("const w=await D.getActiveWorkout();return (await D.db.sets.where('workoutId').equals(w.id).toArray()).filter(s=>s.done).map(s=>[s.weight,s.reps])")
    check("ввод 27,5×8", [27.5, 8] in s, s)
    # снять отметку
    await c.click('.ex >> nth=0 >> [data-act="toggle-set"] >> nth=1')
    check("снята", await c.pg.locator(".ex >> nth=0 >> .set.done").count() == 1)
    await c.click('.ex >> nth=0 >> [data-act="toggle-set"] >> nth=1')
    # use-prev
    await c.click('.ex >> nth=1 >> [data-act="use-prev"] >> nth=0')
    v = await c.pg.locator('.ex >> nth=1 >> .set >> nth=0 >> [data-f="weight"]').input_value()
    check("кнопка прошлый подставила вес", v != "", v)
    # добавить/убрать подход
    before = await c.pg.locator(".ex >> nth=0 >> .set").count()
    await c.click('.ex >> nth=0 >> [data-act="add-set"]')
    check("подход добавлен", await c.pg.locator(".ex >> nth=0 >> .set").count() == before + 1)
    await c.click('.ex >> nth=0 >> [data-act="del-last-set"]', 600)
    check("подход убран", await c.pg.locator(".ex >> nth=0 >> .set").count() == before)
    # переместить упражнение ниже
    n0 = await c.pg.locator(".ex-name").first.text_content()
    await c.click('.ex >> nth=0 >> [data-act="ex-menu"]'); await c.click('[data-act="sheet-pick"][data-v="down"]', 500)
    check("перемещено", (await c.pg.locator(".ex-name").nth(1).text_content()) == n0)
    # убрать упражнение
    await c.click('.ex >> nth=6 >> [data-act="ex-menu"]'); await c.click('[data-act="sheet-pick"][data-v="rm"]'); await c.sheet_ok(); await c.wait(500)
    check("убрано", await c.count(".ex") == 6)
    # новое упражнение «свой вес» через пикер
    await c.click('[data-act="pick"][data-mode="workout"]'); await c.pg.fill("#pk-q", "Отжимания узкие тест"); await c.wait(300)
    await c.click('[data-act="pk-create"][data-kind="reps"]', 600)
    check("добавлено", await c.count(".ex") == 7)
    check("без колонки кг", await c.pg.locator(".ex >> nth=6 >> .sets.no-w").count() == 1)
    # без прошлого: ✓ на пустом подходе берёт верх диапазона
    await c.click('.ex >> nth=6 >> [data-act="toggle-set"] >> nth=0')
    r = await c.js("const w=await D.getActiveWorkout();const e=(await D.db.exercises.toArray()).find(x=>x.name==='Отжимания узкие тест');return (await D.db.sets.where('workoutId').equals(w.id).toArray()).filter(s=>s.exerciseId===e.id&&s.done).map(s=>s.reps)")
    check("повторы по умолчанию", r == [12], r)
    # завершить
    await c.click('[data-act="finish"]'); await c.sheet_ok(); await c.wait(800)
    check("итог", await c.count(".stats") == 1)
    w = await c.js("const ws=(await D.db.workouts.toArray()).sort((a,b)=>b.startedAt-a.startedAt);const w=ws[0];const s=await D.db.sets.where('workoutId').equals(w.id).toArray();return {fin:!!w.finishedAt, n:s.length, undone:s.filter(x=>!x.done).length, idx:s.filter(x=>x.exerciseId===s[0].exerciseId).map(x=>x.index).sort()}")
    check("сохранено без неотмеченных", w["fin"] and w["undone"] == 0 and w["n"] == 3, w)
    check("индексы подряд", w["idx"] == list(range(len(w["idx"]))), w)
    await c.click('[data-act="summary-done"]', 600)
    check("таб-бар вернулся", "hidden" not in (await c.pg.get_attribute("#tabbar", "class")))

async def workout_guards(c, ctx):
    await c.start_tpl(1)
    await c.click('[data-act="finish"]')
    check("пустое завершение запрещено", "галочк" in (await c.toast()), await c.toast())
    await c.click('[data-act="close-workout"]', 600)
    check("баннер", await c.count(".active-banner") == 1)
    check("кнопки Начать заблокированы", await c.pg.locator('[data-act="start"][disabled]').count() == 3)
    # перезагрузка: тренировка продолжается, ввод сохраняется
    await c.click('[data-act="open-workout"]', 600)
    row = c.pg.locator(".ex >> nth=0 >> .set >> nth=0")
    await row.locator('[data-f="weight"]').fill("130"); await row.locator('[data-f="reps"]').fill("11")
    await c.pg.reload(); await c.wait(1500)
    check("открылась сама", await c.count(".ex") > 0)
    v = await c.pg.locator('.ex >> nth=0 >> .set >> nth=0 >> [data-f="weight"]').input_value()
    check("ввод пережил перезагрузку", v == "130", v)
    # отмена
    await c.click('[data-act="cancel-workout"]'); await c.sheet_ok(); await c.wait(600)
    check("отменена", await c.js("return !(await D.getActiveWorkout())"))
    check("подходов не осталось", await c.js("return (await D.db.sets.filter(s=>!s.done).count())") == 0)

async def free_workout(c, ctx):
    await c.click('[data-act="start-free"]', 700)
    check("пикер открыт", await c.pg.is_visible("#sheet-bg.on"))
    await c.pg.fill("#pk-q", "Подтягивания"); await c.wait(300)
    await c.pg.locator('[data-act="pk-add"]').first.click(); await c.wait(500)
    await c.click('[data-act="toggle-set"] >> nth=0')
    await c.click('[data-act="finish"]'); await c.sheet_ok(); await c.wait(800)
    w = await c.js("const ws=(await D.db.workouts.toArray()).sort((a,b)=>b.startedAt-a.startedAt);return {t:ws[0].templateId,name:ws[0].name,f:!!ws[0].finishedAt}")
    check("свободная сохранена", w["t"] is None and w["f"], w)

async def cancel_free_with_empty_picker(c, ctx):
    # открыли пустую тренировку и закрыли пикер — тренировка пустая, должна корректно отменяться/завершаться
    await c.click('[data-act="start-free"]', 700)
    await c.pg.mouse.click(200, 60); await c.wait(500)
    check("шторка закрыта", not await c.pg.is_visible("#sheet-bg.on"))
    await c.click('[data-act="finish"]')
    check("нельзя завершить пустую", "галочк" in (await c.toast()), await c.toast())

async def charts(c, ctx):
    await c.click('[data-tab="charts"]', 600)
    cards = await c.count(".chart-card"); check("3 карточки графиков", cards == 3, cards)
    v1 = await c.pg.locator(".cx-val b").first.text_content()
    await c.click('[data-act="metric"][data-v="weight"]', 600)
    v2 = await c.pg.locator(".cx-val b").first.text_content()
    check("метрика переключилась", v1 != v2, (v1, v2))
    await c.pg.reload(); await c.wait(1200)
    await c.click('[data-tab="charts"]', 600)
    check("метрика запомнилась", "on" in (await c.pg.get_attribute('[data-act="metric"][data-v="weight"]', "class")))
    await c.click(".cx-row >> nth=0", 700)
    check("детальный график", await c.count("svg.chart") == 1)
    hist = await c.count(".hist-row"); check("история", hist >= 2, hist)
    # повторный тап по вкладке — назад к списку
    await c.click('[data-tab="charts"]', 600)
    check("вернулись к списку", await c.count(".chart-card") == 3)
    # новая тренировка отражается в графике
    await c.click('[data-tab="workouts"]', 500); await c.start_tpl(0)
    row = c.pg.locator(".ex >> nth=0 >> .set >> nth=0")
    await row.locator('[data-f="weight"]').fill("40"); await row.locator('[data-f="reps"]').fill("10")
    await c.click('.ex >> nth=0 >> [data-act="toggle-set"] >> nth=0')
    await c.click('[data-act="finish"]'); await c.sheet_ok(); await c.wait(800)
    check("рекорд показан", await c.count(".pr") == 1)
    await c.click('[data-act="summary-done"]', 500); await c.click('[data-tab="charts"]', 700)
    v3 = await c.pg.locator(".cx-val b").first.text_content()
    check("график обновился (вес 40)", v3.strip() == "40", v3)

async def template_without_history(c, ctx):
    await c.click('[data-tab="settings"]', 500); await c.click('[data-act="demo-del"]'); await c.sheet_ok(); await c.wait(600)
    await c.click('[data-tab="charts"]', 600)
    check("пустое состояние", await c.count(".chart-card") == 0 and await c.count(".empty") == 1)

async def export_import(c, ctx):
    before = await c.js("const d=await D.exportAll();return Object.fromEntries(D.TABLES.map(t=>[t,d[t].length]))")
    await c.click('[data-tab="settings"]', 500)
    async with c.pg.expect_download() as dl_info:
        await c.click('[data-act="export"]')
    dl = await dl_info.value
    path = "/tmp/backup.json"; await dl.save_as(path)
    data = json.load(open(path))
    check("в файле все таблицы", all(len(data[t]) == before[t] for t in before), {t: len(data[t]) for t in before})
    # портим данные и восстанавливаем
    await c.click('[data-act="demo-del"]'); await c.sheet_ok(); await c.wait(500)
    await c.pg.set_input_files("#import-file", path); await c.wait(400); await c.sheet_ok(); await c.wait(900)
    after = await c.js("const d=await D.exportAll();return Object.fromEntries(D.TABLES.map(t=>[t,d[t].length]))")
    check("импорт вернул всё", after == before, (before, after))
    # кривой файл
    open("/tmp/bad.json", "w").write('{"foo":1}')
    await c.pg.set_input_files("#import-file", "/tmp/bad.json"); await c.wait(500)
    check("кривой файл отклонён", "не файл" in (await c.toast()), await c.toast())
    open("/tmp/bad2.json", "w").write('not json')
    await c.pg.set_input_files("#import-file", "/tmp/bad2.json"); await c.wait(500)
    check("не-JSON отклонён", await c.toast() != "", "нет сообщения")
    # отмена импорта ничего не меняет
    await c.click('[data-act="demo-del"]'); await c.sheet_ok(); await c.wait(500)
    n = await c.js("return await D.db.workouts.count()")
    await c.pg.set_input_files("#import-file", path); await c.wait(400); await c.click('[data-act="sheet-cancel"]', 500)
    check("отмена импорта", await c.js("return await D.db.workouts.count()") == n)

async def demo_keeps_real(c, ctx):
    await c.start_tpl(0)
    await c.click('[data-act="toggle-set"] >> nth=0')
    await c.click('[data-act="finish"]'); await c.sheet_ok(); await c.wait(700); await c.click('[data-act="summary-done"]', 400)
    await c.click('[data-tab="settings"]', 500); await c.click('[data-act="demo-del"]'); await c.sheet_ok(); await c.wait(600)
    check("осталась моя тренировка", await c.js("return await D.db.workouts.count()") == 1)
    await c.click('[data-act="demo-add"]', 1200)
    check("демо вернулось", await c.js("return await D.db.workouts.count()") > 10)

async def blur_toggle(c, ctx):
    await c.click('[data-tab="settings"]', 500)
    await c.click("#blur-cards")
    check("выключено", not await c.pg.evaluate("document.body.classList.contains('blur-cards')"))
    await c.pg.reload(); await c.wait(1200)
    check("запомнилось", not await c.pg.evaluate("document.body.classList.contains('blur-cards')"))

async def offline(c, ctx):
    await c.pg.reload(); await c.wait(1500)  # SW установлен и контролирует страницу
    ok = await c.pg.evaluate("navigator.serviceWorker && !!navigator.serviceWorker.controller")
    check("service worker активен", ok)
    await ctx.set_offline(True)
    await c.pg.reload(); await c.wait(1500)
    check("работает офлайн", await c.count(".tpl") == 3)
    await ctx.set_offline(False)

async def sheet_dismiss(c, ctx):
    await c.pg.locator('[data-act="tpl-edit"]').first.click(); await c.wait()
    await c.pg.mouse.click(200, 100); await c.wait(500)
    check("тап по фону закрыл", not await c.pg.is_visible("#sheet-bg.on"))
    # свайп вниз
    await c.pg.locator('[data-act="tpl-edit"]').first.click(); await c.wait(600)
    box = await c.pg.locator("#sheet").bounding_box()
    x, y = box["x"] + box["width"] / 2, box["y"] + 30
    await c.pg.mouse.move(x, y); await c.pg.mouse.down()
    for k in range(1, 11): await c.pg.mouse.move(x, y + k * 20); await c.wait(16)
    await c.pg.mouse.up(); await c.wait(600)
    check("свайп закрыл", not await c.pg.is_visible("#sheet-bg.on"))
    # после закрытия кнопки шторки снова работают
    await c.pg.locator('[data-act="tpl-edit"]').first.click(); await c.wait()
    await c.click('[data-act="sheet-pick"][data-v="edit"]', 500)
    check("редактор открылся", await c.count("#tpl-name") == 1)

async def rapid_taps(c, ctx):
    await c.start_tpl(0)
    btn = c.pg.locator('.ex >> nth=0 >> [data-act="toggle-set"] >> nth=0')
    await btn.click(); await btn.click(); await btn.click(); await c.wait(800)
    s = await c.js("const w=await D.getActiveWorkout();return (await D.db.sets.where('workoutId').equals(w.id).toArray()).filter(s=>s.done).length")
    ui = await c.pg.locator(".ex >> nth=0 >> .set.done").count()
    check("UI = БД после быстрых тапов", s == ui, (s, ui))
    # двойной тап по «Начать» не создаёт две тренировки
    await c.click('[data-act="cancel-workout"]'); await c.sheet_ok(); await c.wait(500)
    b = c.pg.locator('[data-act="start"]').first
    await b.click();
    try: await b.click(timeout=300)
    except Exception: pass
    await c.wait(800)
    n = await c.js("return (await D.db.workouts.filter(w=>!w.finishedAt).count())")
    check("одна активная тренировка", n == 1, n)

async def zero_reps_input(c, ctx):
    await c.start_tpl(0)
    row = c.pg.locator(".ex >> nth=0 >> .set >> nth=0")
    await row.locator('[data-f="reps"]').fill("0")
    await c.click('.ex >> nth=0 >> [data-act="toggle-set"] >> nth=0')
    s = await c.js("const w=await D.getActiveWorkout();return (await D.db.sets.where('workoutId').equals(w.id).toArray()).filter(s=>s.done).map(s=>s.reps)")
    ui = await c.pg.locator(".ex >> nth=0 >> .set.done").count()
    check("0 повторов не засчитывается молча", not (ui == 1 and s == [0]), (s, ui))
    await row.locator('[data-f="weight"]').fill("-5"); await row.locator('[data-f="reps"]').fill("8")
    await c.click('.ex >> nth=0 >> [data-act="toggle-set"] >> nth=0')
    s = await c.js("const w=await D.getActiveWorkout();return (await D.db.sets.where('workoutId').equals(w.id).toArray()).filter(s=>s.done).map(s=>s.weight)")
    check("отрицательный вес отклонён", -5 not in s, s)

async def weight_missing_no_prev(c, ctx):
    # новое упражнение с весом, вес не введён, прошлого нет → подход с пустым весом
    await c.start_tpl(0)
    await c.click('[data-act="pick"][data-mode="workout"]'); await c.pg.fill("#pk-q", "Новое с весом"); await c.wait(300)
    await c.click('[data-act="pk-create"][data-kind="weight"]', 600)
    await c.click('.ex >> nth=-1 >> [data-act="toggle-set"] >> nth=0')
    t = await c.toast()
    s = await c.js("const w=await D.getActiveWorkout();const e=(await D.db.exercises.toArray()).find(x=>x.name==='Новое с весом');return (await D.db.sets.where('workoutId').equals(w.id).toArray()).filter(s=>s.exerciseId===e.id&&s.done).map(s=>s.weight)")
    check("без веса не засчитывается (или явно 0)", s == [] or s == [0], (s, t))

async def timer_after_reload(c, ctx):
    await c.start_tpl(0)
    await c.js("const w=await D.getActiveWorkout();await D.db.workouts.update(w.id,{startedAt:Date.now()-65*60000})")
    await c.pg.reload(); await c.wait(1500)
    t = await c.pg.locator(".wk-time").text_content()
    check("таймер считает от старта", t.startswith("1:05"), t)

async def long_names_layout(c, ctx):
    await c.js("const e=await D.db.exercises.toArray();await D.db.exercises.update(e[0].id,{name:'Очень длинное название упражнения которое не влезает в одну строку никак'})")
    await c.start_tpl(0)
    over = await c.pg.evaluate("document.documentElement.scrollWidth > innerWidth")
    check("нет горизонтального скролла", not over)

async def picker_filters(c, ctx):
    await c.click('[data-act="tpl-new"]'); await c.click('[data-act="pick"]', 500)
    total = await c.count(".pk-item")
    await c.click('[data-act="pk-group"][data-v="Пресс"]')
    n = await c.count(".pk-item"); check("фильтр по группе", 0 < n < total, (n, total))
    await c.pg.fill("#pk-q", "скручивания на БЛОКЕ"); await c.wait(300)
    check("поиск без учёта регистра", await c.count(".pk-item") == 1)
    check("нет кнопки создать для существующего", await c.count('[data-act="pk-create"]') == 0)

async def long_workout_summary(c, ctx):
    await c.start_tpl(0)
    await c.click('[data-act="toggle-set"] >> nth=0')
    await c.js("const w=await D.getActiveWorkout();await D.db.workouts.update(w.id,{startedAt:Date.now()-(2*3600+5*60)*1000})")
    await c.click('[data-act="finish"]'); await c.sheet_ok(); await c.wait(1500)
    t = await c.pg.locator(".stats b").first.text_content()
    check("длительность 2:05:xx", t.startswith("2:05:"), t)

async def reps_pr(c, ctx):
    # упражнение на повторы: рекорд по количеству повторов
    await c.start_tpl(1)
    idx = await c.pg.evaluate("[...document.querySelectorAll('.ex')].findIndex(e=>e.querySelector('.sets.no-w'))")
    check("есть упражнение на повторы в дне B", idx >= 0)
    row = c.pg.locator(f".ex >> nth={idx} >> .set >> nth=0")
    await row.locator('[data-f="reps"]').fill("40")
    await c.click(f'.ex >> nth={idx} >> [data-act="toggle-set"] >> nth=0')
    await c.click('[data-act="finish"]'); await c.sheet_ok(); await c.wait(1200)
    txt = await c.pg.locator(".pr").text_content() if await c.count(".pr") else ""
    check("рекорд по повторам", "Подъём ног" in txt, txt)

CASES = [
    ("Первый запуск: сид шаблонов и демо, без дублей", first_launch),
    ("Создание шаблона: валидация, пикер, порядок", template_create),
    ("Редактирование и удаление шаблона", template_edit_delete),
    ("Тренировка: прошлый результат, ввод, ✓, подходы, упражнения, завершение", workout_flow),
    ("Тренировка: защита от пустого завершения, свернуть, перезагрузка, отмена", workout_guards),
    ("Пустая тренировка без шаблона", free_workout),
    ("Пустая тренировка: закрыть пикер, попытка завершить", cancel_free_with_empty_picker),
    ("Графики: метрика, детальный экран, обновление после тренировки, рекорд", charts),
    ("Графики без истории", template_without_history),
    ("Экспорт/импорт JSON, кривые файлы, отмена", export_import),
    ("Демо-данные не трогают реальные тренировки", demo_keeps_real),
    ("Переключатель размытия запоминается", blur_toggle),
    ("Офлайн-режим (service worker)", offline),
    ("Шторки: тап по фону, свайп вниз", sheet_dismiss),
    ("Быстрые повторные тапы", rapid_taps),
    ("Ввод: 0 повторов, отрицательный вес", zero_reps_input),
    ("Подход без веса у нового упражнения", weight_missing_no_prev),
    ("Таймер после перезагрузки", timer_after_reload),
    ("Вёрстка: длинные названия", long_names_layout),
    ("Пикер: фильтр по группе, поиск, без дублей", picker_filters),
    ("Итог длинной тренировки (2+ часа)", long_workout_summary),
    ("Рекорд по повторам для упражнений без веса", reps_pr),
]

async def main():
    only = sys.argv[1:]
    async with async_playwright() as p:
        for i, (title, fn) in enumerate(CASES, 1):
            if only and str(i) not in only: continue
            await run_case(p, f"{i:02d}. {title}", fn)
    for t, st, d in RESULTS: print(("✅" if st == "OK" else "❌"), t, ("— " + d) if d else "")
    print(f"\n{sum(r[1]=='OK' for r in RESULTS)}/{len(RESULTS)} passed")
asyncio.run(main())
