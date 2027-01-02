# The only script of the kit: what CSS cannot do. It is written into a page only when a part of it asks for it (data-kit), and the policy of the page allows
# exactly this text by its hash, so nothing else can run. It changes texts, classes, a few fixed attributes and CSS variables; it never makes markup from text,
# loads nothing, keeps nothing. Keep it that way: tests check what it must not contain.
import base64, hashlib

SCRIPT = """(()=>{const d=document,calm=matchMedia("(prefers-reduced-motion: reduce)").matches,invoker="command" in HTMLButtonElement.prototype,closing="closedBy" in HTMLDialogElement.prototype;
const near=(e,s)=>e.target instanceof Element?e.target.closest(s):null;
d.addEventListener("click",e=>{const b=near(e,"[data-kit]");if(b){const k=b.getAttribute("data-kit");
if(k==="open"&&!invoker){const w=d.getElementById(b.getAttribute("data-target"));if(w&&w.showModal&&!w.open)w.showModal()}
if(k==="copy"&&!b.disabled){b.disabled=true;const s=b.querySelector("span"),t=s.textContent;navigator.clipboard.writeText(b.getAttribute("data-value")).then(()=>{s.textContent="Copied"}).finally(()=>{setTimeout(()=>{s.textContent=t;b.disabled=false},1400)})}
if(k==="prev"||k==="next"){const t=b.closest(".kit-carousel").querySelector(".kit-track");t.scrollBy({left:(k==="next"?1:-1)*(getComputedStyle(t).direction==="rtl"?-1:1)*t.clientWidth*.8,behavior:calm?"auto":"smooth"})}}
if(!closing&&e.target.tagName==="DIALOG"){const r=e.target.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)e.target.close()}});
d.addEventListener("input",e=>{const i=near(e,"[data-kit=filter]");if(!i)return;const q=i.value.toLowerCase();i.parentNode.querySelectorAll(".kit-results li").forEach(l=>{l.hidden=!l.textContent.toLowerCase().includes(q)})});
d.addEventListener("keydown",e=>{const w=near(e,".kit-command");if(!w||(e.key!=="ArrowDown"&&e.key!=="ArrowUp"&&e.key!=="Enter"))return;const a=[...w.querySelectorAll(".kit-results li:not([hidden]) a")];if(!a.length)return;
const i=a.indexOf(d.activeElement);if(e.key==="Enter"){if(i<0){e.preventDefault();a[0].click()}return}e.preventDefault();a[i<0?(e.key==="ArrowDown"?0:a.length-1):(i+(e.key==="ArrowDown"?1:-1)+a.length)%a.length].focus()});
if(!calm){let last=null;const reset=()=>{if(last){["--kit-x","--kit-y","--kit-rx","--kit-ry","--kit-mx","--kit-my"].forEach(n=>last.style.removeProperty(n));last=null}};
d.addEventListener("pointermove",e=>{const m=near(e,"[data-kit=spotlight],[data-kit=tilt],[data-kit=magnetic]");if(m!==last)reset();if(!m)return;last=m;const r=m.getBoundingClientRect(),x=(e.clientX-r.left)/r.width,y=(e.clientY-r.top)/r.height,k=m.getAttribute("data-kit");
if(k==="spotlight"){m.style.setProperty("--kit-x",(x*100).toFixed(1)+"%");m.style.setProperty("--kit-y",(y*100).toFixed(1)+"%")}
else if(k==="tilt"){m.style.setProperty("--kit-rx",((.5-y)*8).toFixed(2)+"deg");m.style.setProperty("--kit-ry",((x-.5)*8).toFixed(2)+"deg")}
else{m.style.setProperty("--kit-mx",((x-.5)*14).toFixed(1)+"px");m.style.setProperty("--kit-my",((y-.5)*14).toFixed(1)+"px")}});
d.addEventListener("pointerleave",reset)}})();"""

HASH = base64.b64encode(hashlib.sha256(SCRIPT.encode()).digest()).decode()
SOURCE = f"'sha256-{HASH}'"

# Does a page need the script?
def needed(body: str) -> bool: return " data-kit=\"" in body
