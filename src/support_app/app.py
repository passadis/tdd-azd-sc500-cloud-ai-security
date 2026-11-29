from fastapi import FastAPI, HTTPException
from fastapi.responses import HTMLResponse, JSONResponse

from .ai import ModelConfigurationError, ModelResponseError, answer, configured
from .data import CASES, get_case
from .models import AssistanceRequest, SupportCase
from .telemetry import configure_telemetry, logger

app = FastAPI(title="Contoso Support Copilot", version="0.2.0")
configure_telemetry(app)


@app.get("/healthz")
def healthz() -> dict[str, str]:
    return {"status": "ok"}


@app.get("/readyz")
def readyz() -> JSONResponse:
    model_configured = configured()
    payload = {"status": "ready" if model_configured else "not_ready", "model_configured": model_configured}
    return JSONResponse(payload, status_code=200 if model_configured else 503)


@app.get("/api/cases", response_model=list[SupportCase])
def list_cases() -> list[SupportCase]:
    return CASES


@app.post("/api/assist")
def assist(request: AssistanceRequest) -> dict[str, str]:
    case = get_case(request.case_id) if request.case_id else None
    if request.case_id and case is None:
        raise HTTPException(status_code=404, detail="Support case not found.")
    context = case.model_dump_json() if case else "No case selected."
    # Log outcome metadata only; questions and answers are not recorded.
    try:
        result = {"answer": answer(request.question, context)}
    except ModelConfigurationError as exc:
        logger.warning("assist_failed", extra={"case_id": request.case_id, "reason": "model_not_configured"})
        raise HTTPException(status_code=503, detail=str(exc)) from exc
    except ModelResponseError as exc:
        logger.warning("assist_failed", extra={"case_id": request.case_id, "reason": "model_error"})
        raise HTTPException(status_code=502, detail=str(exc)) from exc
    logger.info("assist_completed", extra={"case_id": request.case_id})
    return result


@app.get("/", response_class=HTMLResponse)
def home() -> str:
    return """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Contoso Support Copilot</title>
<style>
body{font:16px system-ui;margin:0;background:#f4f7fb;color:#17233c}main{max-width:900px;margin:2rem auto;padding:1.5rem;background:white;border-radius:12px}
textarea,select,button{font:inherit;padding:.7rem;margin:.3rem 0;width:100%;box-sizing:border-box}button{background:#1769aa;color:#fff;border:0;border-radius:6px;cursor:pointer}
.case{border:1px solid #d8e1ee;border-radius:8px;padding:.7rem;margin:.5rem 0;cursor:pointer}.selected{border-color:#1769aa;background:#edf6ff}
#result{white-space:pre-wrap;background:#f4f7fb;padding:1rem;border-radius:6px;min-height:2rem}
</style></head><body><main><h1>Contoso Support Copilot</h1>
<p>Fictional SC-500 support demo. Select a synthetic case and ask for guidance.</p>
<section id="cases">Loading cases…</section>
<textarea id="question" rows="3" placeholder="What should I check first?"></textarea>
<button id="ask">Ask the assistant</button><p id="result"></p>
<script>
let selected=null;
fetch('/api/cases').then(r=>r.json()).then(cases=>{document.querySelector('#cases').innerHTML=cases.map(c=>
`<div class="case" data-id="${c.id}"><b>${c.id}: ${c.title}</b><br>${c.description}<br><small>${c.severity} · ${c.status}</small></div>`).join('');
document.querySelectorAll('.case').forEach(el=>el.onclick=()=>{document.querySelectorAll('.case').forEach(x=>x.classList.remove('selected'));el.classList.add('selected');selected=el.dataset.id;});});
document.querySelector('#ask').onclick=async()=>{const result=document.querySelector('#result');result.textContent='Working…';
const r=await fetch('/api/assist',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({question:document.querySelector('#question').value,case_id:selected})});
const data=await r.json();result.textContent=r.ok?data.answer:`Error: ${data.detail||'Request failed'}`;};
</script></main></body></html>"""
