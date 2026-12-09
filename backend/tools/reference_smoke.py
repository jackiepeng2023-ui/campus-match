#!/usr/bin/env python3
"""
正式模式（APP_SEED_MODE=reference）的冒煙測試：沒有示範學生，從註冊開始走一遍
  註冊（條款 v2、AI 同意分開記錄）→ 從正式科目表填成績 → 能力盤點 → 自述證據與管理員驗證 → 三個 Agent → 規則模式的 AI 助理 → 待確認動作

  （3.1 起正式模式必須換掉 JWT 密鑰；資料庫裡已經有學生帳號時要重建，還得加 APP_ALLOW_DESTRUCTIVE_RESET=true）
  APP_SEED_MODE=reference APP_RESET_ON_START=true APP_DEMO_CLOCK=false APP_JWT_SECRET=<至少 32 字元> APP_ADMIN_EMAIL=admin@campus.test APP_ADMIN_PASSWORD='Ref-Mode-Check-1' java -jar target/campus-match-1.0.0.jar
  python3 tools/reference_smoke.py [--base http://localhost:8080] [--admin admin@campus.test] [--password Ref-Mode-Check-1]

會註冊兩位測試學生並建立案件：只能對剛重建、可丟棄的資料庫執行，不要對正式資料庫執行。後端不要設定 APP_ANTHROPIC_API_KEY（這裡驗證的是沒有金鑰時的規則模式）。
"""
import argparse, json, sys, time, urllib.request, urllib.parse
ap = argparse.ArgumentParser(); ap.add_argument("--base", default="http://localhost:8080"); ap.add_argument("--admin", default="admin@campus.test"); ap.add_argument("--password", default="Ref-Mode-Check-1")
A = ap.parse_args()
BASE = A.base + "/api/v1"
def call(m, path, body=None, tok=None, expect=None):
    req=urllib.request.Request(BASE+path, method=m, data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type","application/json")
    if tok: req.add_header("Authorization","Bearer "+tok)
    try:
        with urllib.request.urlopen(req, timeout=60) as r: s, d = r.status, json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e: s, d = e.code, json.loads(e.read() or b"null")
    if expect and s != expect: print("UNEXPECTED", m, path, s, d); sys.exit(1)
    return s, d
N=[0]
def ok(name, cond, detail=""):
    if not cond: print("  ✗", name, detail); sys.exit(1)
    N[0]+=1; print("  ✓", name, detail)
meta=call("GET","/meta",expect=200)[1]
ok("參考資料", len(meta["skills"])==57 and len(meta["departments"])>=70 and len(meta["certificateCatalog"])==36, f'{len(meta["skills"])} 技能、{len(meta["departments"])} 系所、{len(meta["certificateCatalog"])} 證照、條款 {meta["termsVersion"]}')
s,r=call("POST","/auth/login",{"account":"student001@example.edu","password":"demo1234"}); ok("沒有示範帳號", s in (400,401,404), str(s))
admin=call("POST","/auth/login",{"account":A.admin,"password":A.password},expect=200)[1]["token"]
ov=call("GET","/analytics/overview",None,admin,200)[1]; ok("沒有示範學生與案件", ov["students"]==0, str({k:ov[k] for k in list(ov)[:4]}))
comps=call("GET","/admin/competitions",None,admin,200)[1]; teachers=call("GET","/teachers",None,admin,200)[1]
ok("競賽與教師資料", len(comps)==28 and len(teachers)==305, f"{len(comps)} 競賽、{len(teachers)} 教師")
ok("教師資料沒有聯絡方式", not any("@" in json.dumps(t, ensure_ascii=False).replace(t.get("profileUrl") or "", "").replace(t.get("sourceUrl") or "", "") for t in teachers))
cs=[d for d in meta["departments"] if d["name"]=="資訊工程學系"][0]
def register(no, name, consent_ai):
    body={"studentNo":no,"name":name,"email":f"{no.lower()}@campus.test","password":"Ref-Mode-Stu-1","degree":"BACHELOR","year":3,"departmentId":cs["id"],"entryYear":113,"expectedGraduation":"2028-06-30","hoursPerWeek":10,"consent":True,"aiConsent":consent_ai}
    return call("POST","/auth/register",body,expect=200)[1]
s,r=call("POST","/auth/register",{"studentNo":"D0000000","name":"x","email":"x@campus.test","password":"Ref-Mode-Stu-1","degree":"BACHELOR","year":3,"departmentId":cs["id"],"entryYear":113,"expectedGraduation":"2028-06-30","hoursPerWeek":10,"consent":False})
ok("未同意條款不能註冊", s==400, r.get("message",""))
a=register("D1234501","測試生甲",True); b=register("D1234502","測試生乙",False)
TA,TB=a["token"],b["token"]
ok("註冊後 Skill Profile 是空的、AI 同意各自記錄", a["user"]["skills"]==[] and a["user"]["aiConsent"] is True and b["user"]["aiConsent"] is False)
courses=call("GET",f'/courses?departmentId={cs["id"]}&degree=BACHELOR&entryYear=113&requirement=REQUIRED',None,TA,200)[1]
mapped=[c for c in courses if c["skills"]][:8]
ok("正式科目表（資工 113 必修）", len(courses)>20 and len(mapped)==8, f'{len(courses)} 門，其中 {len([c for c in courses if c["skills"]])} 門有技能對照')
for tok,scores in ((TA,[92,88,85,81,78,74,70,66]),(TB,[65,72,90,60,83,77,95,68])):
    call("PUT","/me/grades",[{"courseId":c["id"],"score":sc,"semester":None,"skillIds":[]} for c,sc in zip(mapped,scores)],tok,200)
meA=call("GET","/me",None,TA,200)[1]
ok("能力盤點：成績 → 技能／等級／證據", len(meA["skills"])>=2 and all(s["trust"]=="COURSE" and s["evidence"] for s in meA["skills"]), "、".join(f'{s["name"]} {s["score"]}{s["tier"]}' for s in meA["skills"][:5]))
call("POST","/me/credentials",{"type":"PORTFOLIO","title":"課堂專題網站","tier":2,"proofUrl":"https://example.edu/p","skillIds":[meta["skills"][0]["id"]]},TA,200)
pend=call("GET","/admin/evidence?verified=false",None,admin,200)[1]
ok("自述證據進入待驗證清單", len(pend)==1 and pend[0]["title"]=="課堂專題網站")
call("PUT",f'/admin/evidence/credential/{pend[0]["id"]}',{"verified":True},admin,200)
sk=[s for s in call("GET","/me",None,TA,200)[1]["skills"] if s["skillId"]==meta["skills"][0]["id"]][0]
ok("管理員驗證後變成已驗證", sk["trust"]=="VERIFIED", f'{sk["name"]} {sk["tier"]}・{sk["trustLabel"]}')
rec=call("GET","/agents/competitions?limit=5",None,TA,200)[1]
ok("競賽 Agent", rec["recommended"] and all(c["reasons"] for c in rec["recommended"]), f'可報名 {rec["totalEligible"]} 筆，第一名「{rec["recommended"][0]["shortName"]}」{rec["recommended"][0]["fit"]}')
cid=rec["recommended"][0]["id"]
tm=call("POST","/agents/teammates",{"competitionId":cid,"limit":5},TA,200)[1]
ok("學生 Agent（只有兩位學生）", "gaps" in tm and "candidates" in tm, f'缺口 {len(tm["gaps"])}、候選 {len(tm["candidates"])}')
th=call("POST","/agents/teachers",{"competitionId":cid,"limit":3},TA,200)[1]
ok("教師 Agent", th["teachers"] and all(t["toConfirm"] and t["reasons"] for t in th["teachers"]), "、".join(f'{t["name"]}（{t["department"]}）{t["fit"]}' for t in th["teachers"]))
st=call("GET","/assistant/status",None,TA,200)[1]
ok("沒有金鑰 → 規則模式", st["mode"]=="RULE" and not st["llmEnabled"], st["notice"])
r=call("POST","/assistant/messages",{"sessionId":None,"text":"我想參加比賽，幫我規劃"},TA,200)[1]
for i in range(100):
    time.sleep(0.2); m=call("GET",f'/assistant/messages/{r["assistantMessageId"]}',None,TA,200)[1]
    if m["status"]!="RUNNING": break
ok("AI 助理（規則模式）完成多步驟任務", m["mode"]=="RULE" and m["status"]=="DONE" and [c["type"] for c in m["cards"]][:4]==["profile","competitions","teammates","teachers"], f'{[s["tool"] for s in m["steps"]]}')
act=[c for c in m["cards"] if c["type"]=="action"]
if act:
    done=call("POST",f'/assistant/actions/{act[0]["actionId"]}/confirm',{},TA,200)[1]
    ok("確認後建立案件", done["status"]=="DONE" and done["result"]["caseId"], str(done["result"].get("invited")))
# ---- 3.1 主線：正式模式從空的資料庫開始也走得通（開隊 → 隊伍牆 → 申請 → 洽談 → 接受 → 隊伍群組） ----
mine={t["competition"]["id"] for t in call("GET","/cases/wall?mine=true",None,TA,200)[1]}
# 開隊要先對照官方公告按「人數確認」（待改進事項 題 5）：挑一場比賽資料有每隊人數、兩個人就能成隊的
comp=[c for c in call("GET","/competitions?status=open",None,TB,200)[1] if c["id"] not in mine and c.get("teamMin") and (c.get("teamMax") or 0)>1 and c["teamMin"]<=2][0]
new_team={"competitionId":comp["id"],"title":"冒煙測試隊","need":1,"intro":"","skills":[{"skillId":meA["skills"][0]["skillId"],"required":False}]}
s,r=call("POST","/cases",new_team,TB); ok("3.1 開隊：沒有按「人數確認」不能開隊", s==400 and "人數確認" in r["message"], r["message"])
team=call("POST","/cases",dict(new_team,sizeConfirmed=True),TB,200)[1]
ok("3.1 開隊：直接招募中，截止日由比賽帶入，記下每隊人數與每週時數", team["status"]=="OPEN" and team["competitionId"]==comp["id"] and team["sizeConfirmedAt"] and team["sizeMin"]==comp["teamMin"] and team["hoursPerWeek"]==4,
   f'{comp.get("shortName") or comp["name"]}，剩 {team["daysLeft"]} 天，每隊 {team["sizeMin"]}–{team["sizeMax"]} 人，每週 {team["hoursPerWeek"]} 小時')
card=[t for t in call("GET",f'/cases/wall?competitionId={comp["id"]}',None,TA,200)[1] if t["id"]==team["id"]][0]
ok("3.1 隊伍牆與適合我", card["fit"] and card["fit"]["passed"], "、".join(card["fit"]["tags"]))
e=call("POST",f'/roles/{card["fit"]["roleId"]}/engagements',{"direction":"APPLY","message":"冒煙測試：想加入"},TA,200)[1]
conv=[c for c in call("GET","/conversations",None,TB,200)[1] if c["kind"]=="TALK" and c["engagement"]["id"]==e["id"]][0]
ok("3.1 申請時建立洽談對話，隊長看到未讀", conv["unread"]==2 and conv["peer"]["name"]=="測試生甲")
call("POST",f'/conversations/{conv["id"]}/messages',{"body":"歡迎，先聊聊"},TB,200)
ok("3.1 訊息送達對方（未讀 1）", [c for c in call("GET","/conversations",None,TA,200)[1] if c["id"]==conv["id"]][0]["unread"]==1)
d=call("POST",f'/engagements/{e["id"]}/accept',{},TB,200)[1]
ok("3.1 接受後名額收滿、自動成隊", d["status"]=="FORMED" and len(d["members"])==2)
gid=call("GET",f'/cases/{team["id"]}/conversation',None,TA,200)[1]["conversationId"]
ok("3.1 新成員進了隊伍群組", any("成隊" in m["body"] for m in call("GET",f'/conversations/{gid}/messages',None,TA,200)[1]))
s,r=call("POST",f'/cases/{team["id"]}/registration',{},TB)
ok("3.1 標記已報名（人數不到比賽下限時會說明）", (s==200 and r["rosterLocked"]) or (s==409 and r["code"]=="TEAM_TOO_SMALL"), "已鎖定名單" if s==200 else r["message"])
s,r=call("POST","/admin/clock",{"hours":1},admin); ok("正式模式不能快轉時間", s in (400,403,404), str(s))
s,r=call("POST","/admin/reset",{},admin); ok("正式模式不能重置資料", s in (400,403,404), str(s))
ex=call("GET","/admin/extract/status",None,admin,200)[1]
ok("AI 擷取狀態", ex is not None, json.dumps(ex, ensure_ascii=False)[:160])
# ---- 3.1 第 3 批：想參加的比賽、學生投稿與審核、AI 總開關，正式模式（沒有示範資料、沒有金鑰）也走得通 ----
ok("同意條款版本是 v2.1（AI 同意多了成長建議的告知）", meta["termsVersion"]=="v2.1")
w=call("PUT",f'/me/wanted-competitions/{comp["id"]}',None,TA,200)[1]
wl=call("GET","/me/wanted-competitions",None,TA,200)[1]
ok("3.1 想參加的比賽：加入後列在自己的清單", w["wanted"] and wl["count"]==1 and wl["items"][0]["id"]==comp["id"] and "gaps" in wl["items"][0])
sub=call("POST","/me/competition-submissions",{"name":"冒煙測試盃","url":"https://contest.campus.test/smoke","teamMin":2,"teamMax":4},TB,200)[1]
ok("3.1 投稿比賽：等待審核，學生的清單看不到", sub["status"]=="PENDING" and sub["id"] not in [c["id"] for c in call("GET","/competitions?status=all",None,TA,200)[1]])
s,r=call("PUT",f'/admin/competitions/{sub["id"]}/approval',{"approved":True},admin); ok("3.1 沒補技能不能核准", s==409 and r["code"]=="INCOMPLETE", r["message"])
done=call("PUT",f'/admin/competitions/{sub["id"]}',{"name":"冒煙測試盃","url":"https://contest.campus.test/smoke","sourceUrl":"https://contest.campus.test/smoke","teamMin":2,"teamMax":4,"approved":True,
                                                   "skills":[{"skillId":meA["skills"][0]["skillId"],"minLevel":1,"importance":"CORE"}]},admin,200)[1]
ok("3.1 管理員補技能並上架後，學生看得到，投稿人收到通知", done["approved"] and done["reviewStatus"]=="APPROVED" and sub["id"] in [c["id"] for c in call("GET","/competitions?status=all",None,TA,200)[1]]
   and any(n["type"]=="COMP_REVIEW" for n in call("GET","/me/notifications",None,TB,200)[1]["items"]))
ai=call("GET","/admin/ai",None,admin,200)[1]; gs=call("GET","/me/growth-advice/status",None,TA,200)[1]
ok("AI 總開關預設開著；沒有金鑰時成長建議只能自己複製去貼", ai["switchOn"] and not ai["hasKey"] and not ai["enabled"] and gs["available"] is False and gs["reason"]=="NO_KEY"
   and call("POST","/me/growth-prompt",{"goal":"成為工程師","question":"該補什麼"},TA)[0]==200)
# ---- 3.1 第 4 批：比賽抓取在正式模式的預設值（全部關閉；沒有設定聯絡方式就不對外連線）----
cr=call("GET","/admin/crawl",None,admin,200)[1]
ok("比賽抓取預設全部關閉：總開關關、兩個內建來源都關、沒有自動抓取、沒有候選", cr["enabled"] is False and len(cr["sources"])==2 and all(s["builtin"] for s in cr["sources"])
   and not any(s["enabled"] or s["autoFetch"] for s in cr["sources"]) and cr["newCandidates"]==0)
s,r=call("GET","/admin/crawl",None,TA); ok("學生不能用比賽抓取", s==403, str(s))
call("PUT","/admin/crawl/switch",{"on":True},admin,200)
s,r=call("POST","/admin/crawl/paste",{"url":"https://contest.campus.test/smoke-page"},admin)
ok("沒有設定聯絡方式（APP_CRAWL_CONTACT）：打開總開關也不會對外連線", cr["hasContact"] is False and s==409 and r["code"]=="NO_CONTACT", r["message"])
call("PUT","/admin/crawl/switch",{"on":False},admin,200)
ok("總開關關回去", call("GET","/admin/crawl",None,admin,200)[1]["enabled"] is False)
print(f"\n正式模式冒煙測試通過（{N[0]} 項）")
