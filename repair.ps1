# repair.ps1 — run from the folder that contains PrintShop.sln, with Visual Studio CLOSED
$ErrorActionPreference = "Stop"
$root   = $PSScriptRoot
$shared = Join-Path $root "PrintShop.Shared"
$web    = Join-Path $root "PrintShop"
$maui   = Join-Path $root "PrintShop.Maui"

foreach ($d in $shared, $web, $maui) { if (-not (Test-Path $d)) { throw "Folder not found: $d  (put repair.ps1 next to PrintShop.sln)" } }
if (Get-Process devenv -ErrorAction SilentlyContinue) { throw "Close Visual Studio first, then run this again." }

function Write-File($path, $text) {
    $dir = Split-Path $path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  wrote   $($path.Substring($root.Length + 1))"
}
function Remove-Safe($path) {
    if (Test-Path $path) { Remove-Item $path -Recurse -Force; Write-Host "  removed $($path.Substring($root.Length + 1))" }
}

# =====================================================================
Write-Host "`n[1/5] Shared library"
# =====================================================================
Write-File "$shared\wwwroot\ps.css" @'
/* PrintShop — ONE stylesheet for the web app and the Android app. Do not split it. */

:root{--ps-side-w:268px;--ps-rail-w:80px;--ps-top-h:64px;--ps-bottom-h:84px;--ps-radius:12px;
  --ps-shadow:0 1px 2px rgba(16,24,40,.04),0 14px 30px -20px rgba(16,24,40,.22)}
*,*::before,*::after{box-sizing:border-box}
html,body{margin:0;min-height:100%}
body{font-family:'Inter','Segoe UI',Roboto,system-ui,-apple-system,sans-serif;color:var(--mud-palette-text-primary);
  -webkit-font-smoothing:antialiased;overflow-x:hidden;-webkit-tap-highlight-color:transparent;overscroll-behavior-y:none;
  background:
    radial-gradient(900px 420px at 92% -8%,color-mix(in srgb,var(--mud-palette-primary) 11%,transparent),transparent 70%),
    radial-gradient(700px 380px at -5% 105%,color-mix(in srgb,var(--mud-palette-secondary) 9%,transparent),transparent 70%),
    var(--mud-palette-background);
  background-attachment:fixed}
h1:focus{outline:none}
a{color:inherit}
.ps-spacer{flex:1}

/* ---------- MudBlazor polish ---------- */
.mud-button-root{text-transform:none!important;letter-spacing:0!important;font-weight:600}
.mud-button-filled.mud-button-filled-primary{box-shadow:0 8px 18px -8px color-mix(in srgb,var(--mud-palette-primary) 80%,transparent)}
.mud-input-numeric-spin{display:none}
.mud-table-head .mud-table-cell{font-size:.6875rem;font-weight:700;letter-spacing:.05em;text-transform:uppercase;color:var(--mud-palette-text-secondary);background:color-mix(in srgb,var(--mud-palette-text-primary) 3.5%,transparent)}
.mud-table-hover .mud-table-row:hover{background:color-mix(in srgb,var(--mud-palette-primary) 6%,transparent)!important}
[data-compact="true"] .mud-table-cell{padding:6px 12px}
[data-compact="true"] .ps-card{padding:10px 14px}

/* ---------- app shell ---------- */
.ps-shell{display:grid;grid-template-columns:var(--ps-side-w) minmax(0,1fr);min-height:100dvh}
.ps-shell.is-collapsed{grid-template-columns:var(--ps-rail-w) minmax(0,1fr)}
.ps-main{min-width:0;display:flex;flex-direction:column}
.ps-content{width:100%;max-width:1680px;margin:0 auto;padding:16px}
@keyframes ps-rise{from{opacity:0;transform:translateY(6px)}to{opacity:1;transform:none}}
.ps-content>*{animation:ps-rise .28s ease both}

/* ---------- sidebar ---------- */
.ps-sb{position:sticky;top:0;height:100dvh;display:flex;flex-direction:column;gap:4px;padding:16px 12px 14px;overflow:hidden auto;scrollbar-width:none;color:rgba(255,255,255,.78);
  background:
    radial-gradient(280px 220px at 0% 0%,color-mix(in srgb,var(--mud-palette-secondary) 30%,transparent),transparent 70%),
    radial-gradient(320px 280px at 100% 100%,color-mix(in srgb,var(--mud-palette-primary) 60%,transparent),transparent 70%),
    linear-gradient(180deg,color-mix(in srgb,var(--mud-palette-primary) 40%,#07151a),color-mix(in srgb,var(--mud-palette-primary) 18%,#050b0e));
  border-right:1px solid rgba(255,255,255,.07)}
.ps-sb::-webkit-scrollbar{display:none}
.ps-sb-brand{display:flex;align-items:center;gap:12px;padding:6px 8px 12px;color:#fff;text-decoration:none}
.ps-sb-logo{display:grid;place-items:center;flex:none;width:40px;height:40px;border-radius:13px;color:#111;background:linear-gradient(135deg,var(--mud-palette-secondary),color-mix(in srgb,var(--mud-palette-secondary) 55%,#fff));box-shadow:0 10px 20px -10px var(--mud-palette-secondary)}
.ps-sb-name{display:flex;flex-direction:column;min-width:0;line-height:1.15}
.ps-sb-name b{overflow:hidden;font-size:1rem;letter-spacing:-.01em;white-space:nowrap;text-overflow:ellipsis}
.ps-sb-name small{font-size:.6875rem;opacity:.6}
.ps-sb-nav{display:flex;flex-direction:column;gap:3px;flex:1}
.ps-sb-label{margin:14px 10px 4px;font-size:.625rem;font-weight:700;letter-spacing:.14em;text-transform:uppercase;opacity:.45}
.ps-nl{position:relative;display:flex;align-items:center;gap:12px;padding:6px 10px 6px 6px;border-radius:calc(var(--ps-radius) + 2px);color:rgba(255,255,255,.74);font-size:.875rem;font-weight:500;text-decoration:none;transition:background .18s,color .18s}
.ps-nl:hover{background:rgba(255,255,255,.07);color:#fff}
.ps-nl-ico{display:grid;place-items:center;flex:none;width:34px;height:34px;border-radius:11px;background:rgba(255,255,255,.07);transition:background .18s,transform .18s}
.ps-nl:hover .ps-nl-ico{transform:scale(1.07)}
.ps-nl.active{background:rgba(255,255,255,.12);color:#fff;font-weight:600;box-shadow:inset 0 0 0 1px rgba(255,255,255,.1)}
.ps-nl.active .ps-nl-ico{color:#111;background:linear-gradient(135deg,var(--mud-palette-secondary),color-mix(in srgb,var(--mud-palette-secondary) 60%,#fff));box-shadow:0 10px 18px -10px var(--mud-palette-secondary)}
.ps-nl.active::before{content:"";position:absolute;left:-12px;top:22%;bottom:22%;width:4px;border-radius:0 4px 4px 0;background:var(--mud-palette-secondary)}
.ps-nl-text{flex:1;min-width:0;overflow:hidden;white-space:nowrap;text-overflow:ellipsis}
.ps-nl-badge{display:grid;place-items:center;min-width:22px;height:22px;padding:0 7px;border-radius:999px;background:var(--mud-palette-secondary);color:#111;font-size:.6875rem;font-weight:800}
.ps-sb-today{display:flex;flex-direction:column;gap:6px;margin-top:8px;padding:12px 14px;border:1px solid rgba(255,255,255,.12);border-radius:calc(var(--ps-radius) + 4px);background:rgba(255,255,255,.07)}
.ps-sb-today-label{font-size:.625rem;font-weight:700;letter-spacing:.14em;text-transform:uppercase;opacity:.6}
.ps-sb-today-amt{font-size:1.375rem;letter-spacing:-.02em;color:#fff}
.ps-sb-prog{height:6px;overflow:hidden;border-radius:999px;background:rgba(255,255,255,.14)}
.ps-sb-prog>i{display:block;height:100%;border-radius:inherit;background:linear-gradient(90deg,var(--mud-palette-secondary),#fff)}
.ps-sb-today-sub{font-size:.6875rem;opacity:.65}
.ps-sb-collapse{display:flex;align-items:center;justify-content:center;gap:8px;height:36px;margin-top:6px;border:1px solid rgba(255,255,255,.12);border-radius:var(--ps-radius);background:transparent;color:rgba(255,255,255,.7);font:inherit;font-size:.75rem;cursor:pointer}
.ps-sb-collapse:hover{background:rgba(255,255,255,.08);color:#fff}

/* collapsed rail */
.is-collapsed :is(.ps-sb-name,.ps-nl-text,.ps-sb-label,.ps-sb-today,.ps-sb-collapse-text){display:none}
.is-collapsed .ps-nl{justify-content:center;padding:6px}
.is-collapsed .ps-sb-brand{justify-content:center;padding-inline:0}
.is-collapsed .ps-nl-badge{position:absolute;top:1px;right:6px;min-width:16px;height:16px;padding:0 4px;font-size:.5625rem}

/* ---------- header ---------- */
.ps-hdr{position:sticky;top:0;z-index:20;display:flex;align-items:center;gap:8px;height:var(--ps-top-h);padding:0 22px;background:color-mix(in srgb,var(--mud-palette-background) 72%,transparent);backdrop-filter:blur(14px) saturate(150%);border-bottom:1px solid color-mix(in srgb,var(--mud-palette-lines-default) 70%,transparent)}
.ps-hdr-brand{display:none;text-decoration:none}
.ps-hdr-title{display:flex;flex-direction:column;min-width:0;line-height:1.15}
.ps-hdr-title b{font-size:1.0625rem;letter-spacing:-.01em}
.ps-hdr-title span{color:var(--mud-palette-text-secondary);font-size:.75rem}
.ps-qa{display:inline-flex;align-items:center;gap:6px;height:38px;padding:0 15px 0 11px;border-radius:999px;color:var(--mud-palette-primary-text);background:linear-gradient(135deg,var(--mud-palette-primary),color-mix(in srgb,var(--mud-palette-primary) 70%,#000));font-size:.8125rem;font-weight:700;cursor:pointer;box-shadow:0 10px 18px -10px var(--mud-palette-primary)}
.ps-avatar{display:grid;place-items:center;flex:none;width:38px;height:38px;margin-left:2px;border-radius:50%;color:#fff;font-weight:700;text-decoration:none;background:linear-gradient(135deg,var(--mud-palette-secondary),var(--mud-palette-primary))}
.ps-iconbtn{position:relative;display:grid;place-items:center;width:40px;height:40px;border-radius:50%;color:var(--mud-palette-text-secondary);cursor:pointer}
.ps-iconbtn:hover{background:color-mix(in srgb,var(--mud-palette-text-primary) 7%,transparent)}
.ps-bell-dot{position:absolute;top:3px;right:2px;min-width:17px;height:17px;padding:0 4px;border-radius:999px;background:var(--mud-palette-error);color:#fff;font-size:.625rem;font-weight:700;line-height:17px;text-align:center}

/* ---------- floating pill navigation (phones) ---------- */
.ps-pill{display:none;position:fixed;left:50%;bottom:calc(12px + env(safe-area-inset-bottom));z-index:40;transform:translateX(-50%);align-items:center;gap:2px;max-width:calc(100vw - 20px);padding:6px;border:1px solid color-mix(in srgb,var(--mud-palette-lines-default) 90%,transparent);border-radius:999px;background:color-mix(in srgb,var(--mud-palette-surface) 82%,transparent);backdrop-filter:blur(16px) saturate(160%);box-shadow:0 14px 34px -10px rgba(0,0,0,.4)}
.ps-pi{display:flex;align-items:center;justify-content:center;gap:6px;min-width:44px;height:44px;padding:0 12px;border-radius:999px;color:var(--mud-palette-text-secondary);font-size:.8125rem;font-weight:700;text-decoration:none;white-space:nowrap;cursor:pointer;transition:background .22s,color .22s}
.ps-pi.active{padding:0 15px 0 12px;background:var(--mud-palette-primary);color:var(--mud-palette-primary-text)}
.ps-pi:not(.active)>span{display:none}
.ps-pi-add{display:grid;place-items:center;width:44px;height:44px;margin:0 3px;border-radius:50%;color:#111;background:linear-gradient(135deg,var(--mud-palette-secondary),color-mix(in srgb,var(--mud-palette-secondary) 65%,#000));box-shadow:0 10px 20px -8px var(--mud-palette-secondary);cursor:pointer}
.ps-pi-menu,.ps-pi-menu>.mud-menu-activator{display:flex}

/* ---------- page pieces ---------- */
.ps-pagehead{display:flex;align-items:flex-end;justify-content:space-between;flex-wrap:wrap;gap:12px;margin-bottom:16px}
.ps-pagehead-actions{display:flex;align-items:center;gap:8px;flex-wrap:wrap}
.ps-title{margin:0;font-size:1.5rem;font-weight:800;letter-spacing:-.02em}
.ps-subtitle{margin:2px 0 0;color:var(--mud-palette-text-secondary);font-size:.8125rem}
.ps-card{background:var(--mud-palette-surface);border:1px solid color-mix(in srgb,var(--mud-palette-lines-default) 85%,transparent);border-radius:var(--ps-radius);padding:14px 16px;box-shadow:var(--ps-shadow)}
.ps-card-head{display:flex;align-items:baseline;justify-content:space-between;gap:8px;margin-bottom:6px}
.ps-card-head b{font-size:.9375rem}
.ps-hint{padding:8px 12px;border-radius:var(--ps-radius);background:color-mix(in srgb,var(--mud-palette-info) 12%,transparent);font-size:.8125rem}
.ps-remind{display:flex;align-items:center;gap:10px;flex-wrap:wrap;margin-top:12px}
.ps-remind>span{flex:1;min-width:160px}
.ps-money{font-variant-numeric:tabular-nums;font-weight:600;white-space:nowrap}
.ps-pos{color:var(--mud-palette-success)}
.ps-neg{color:var(--mud-palette-error)}

/* stat cards */
.ps-stats{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:12px}
.ps-tone-primary{--tone:var(--mud-palette-primary)}
.ps-tone-success{--tone:var(--mud-palette-success)}
.ps-tone-warning{--tone:var(--mud-palette-warning)}
.ps-tone-error{--tone:var(--mud-palette-error)}
.ps-tone-info{--tone:var(--mud-palette-info)}
.ps-stat{position:relative;overflow:hidden;display:flex;align-items:center;gap:12px;min-width:0;background:linear-gradient(135deg,color-mix(in srgb,var(--tone,var(--mud-palette-primary)) 10%,var(--mud-palette-surface)),var(--mud-palette-surface) 58%)}
.ps-stat-icon{display:grid;place-items:center;flex:none;width:44px;height:44px;border-radius:14px;color:#fff;background:linear-gradient(140deg,var(--tone,var(--mud-palette-primary)),color-mix(in srgb,var(--tone,var(--mud-palette-primary)) 60%,#000));box-shadow:0 10px 18px -10px var(--tone,var(--mud-palette-primary))}
.ps-stat-body{display:flex;flex-direction:column;min-width:0}
.ps-stat-title{color:var(--mud-palette-text-secondary);font-size:.75rem;font-weight:500}
.ps-stat-value{overflow:hidden;font-size:1.3125rem;font-weight:700;letter-spacing:-.015em;white-space:nowrap;text-overflow:ellipsis}
.ps-stat-hint{color:var(--mud-palette-text-secondary);font-size:.6875rem}
.ps-stat-link{display:block;min-width:0;color:inherit;text-decoration:none}
.ps-stat-link .ps-card{transition:border-color .15s,transform .15s}
.ps-stat-link:hover .ps-card{border-color:var(--mud-palette-primary);transform:translateY(-1px)}
.ps-spark{position:absolute;right:12px;bottom:10px;width:30%;height:22px;pointer-events:none}
.ps-spark polyline{fill:none;stroke:var(--tone,var(--mud-palette-primary));stroke-width:2;stroke-linejoin:round;stroke-linecap:round;vector-effect:non-scaling-stroke;opacity:.75}

/* dashboard hero */
.ps-hero{position:relative;overflow:hidden;display:flex;align-items:center;justify-content:space-between;gap:20px;padding:22px 26px;border-radius:calc(var(--ps-radius) + 8px);color:#fff;
  background:radial-gradient(440px 240px at 100% 0%,color-mix(in srgb,var(--mud-palette-secondary) 55%,transparent),transparent 70%),linear-gradient(120deg,color-mix(in srgb,var(--mud-palette-primary) 92%,#000),color-mix(in srgb,var(--mud-palette-primary) 55%,#06121a));
  box-shadow:0 24px 44px -26px var(--mud-palette-primary)}
.ps-hero::after{content:"";position:absolute;right:-70px;bottom:-90px;width:250px;height:250px;border:40px solid rgba(255,255,255,.06);border-radius:50%}
.ps-hero-eyebrow{font-size:.75rem;font-weight:600;letter-spacing:.08em;text-transform:uppercase;opacity:.75}
.ps-hero-title{margin:4px 0 2px;font-size:1.75rem;font-weight:800;letter-spacing:-.025em}
.ps-hero-sub{margin:0 0 14px;font-size:.9rem;opacity:.85}
.ps-hero-actions{display:flex;flex-wrap:wrap;gap:8px}
.ps-hbtn{display:inline-flex;align-items:center;gap:6px;height:40px;padding:0 16px;border-radius:999px;background:#fff;color:#0f172a;font-size:.875rem;font-weight:700;text-decoration:none}
.ps-hbtn.ghost{background:rgba(255,255,255,.14);color:#fff;box-shadow:inset 0 0 0 1px rgba(255,255,255,.22)}
.ps-hero-side{position:relative;z-index:1;display:flex;align-items:center;gap:14px}
.ps-ring{--p:0;position:relative;display:grid;place-items:center;flex:none;width:92px;height:92px;border-radius:50%;background:conic-gradient(#fff calc(var(--p)*1%),rgba(255,255,255,.22) 0)}
.ps-ring::before{content:"";position:absolute;inset:9px;border-radius:50%;background:color-mix(in srgb,var(--mud-palette-primary) 72%,#06121a)}
.ps-ring span{position:relative;font-size:1.0625rem;font-weight:800}
.ps-hero-goal{display:flex;flex-direction:column;line-height:1.3}
.ps-hero-goal b{font-size:1.4rem;letter-spacing:-.02em}

/* dashboard grid */
.ps-dash{display:grid;grid-template-columns:repeat(12,minmax(0,1fr));gap:12px;margin-top:12px}
.ps-s8{grid-column:span 8;min-width:0}
.ps-s4{grid-column:span 4;min-width:0}
.ps-stack{display:flex;flex-direction:column;gap:12px}
.ps-sticky{position:sticky;top:calc(var(--ps-top-h) + 12px);align-self:start}
.ps-mini{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:8px 0;border-bottom:1px solid var(--mud-palette-lines-default)}
.ps-mini:last-child{border-bottom:0}
.ps-mini .ps-cell-main{flex:1;min-width:0}
.ps-mini .ps-cell-main b,.ps-mini .ps-cell-main span{overflow:hidden;white-space:nowrap;text-overflow:ellipsis}
.ps-mini-right{display:flex;align-items:center;gap:6px;flex:none}

/* chart */
.ps-chart{display:grid;grid-template-columns:repeat(12,minmax(0,1fr));gap:6px;margin-top:12px}
.ps-chart-col{display:flex;flex-direction:column;min-width:0}
.ps-chart-bars{display:flex;align-items:flex-end;justify-content:center;gap:3px;height:150px}
.ps-chart-bars i{display:block;flex:1;max-width:16px;border-radius:5px 5px 2px 2px}
.ps-bar-s{background:var(--mud-palette-primary)}
.ps-bar-e{background:var(--mud-palette-secondary)}
.ps-chart-lab{margin-top:6px;text-align:center;font-size:.6875rem;color:var(--mud-palette-text-secondary)}
.ps-legend{display:flex;gap:16px;margin-top:10px;font-size:.75rem;color:var(--mud-palette-text-secondary)}
.ps-dot{display:inline-block;width:9px;height:9px;margin-right:6px;border-radius:50%}
.ps-dot-s{background:var(--mud-palette-primary)}
.ps-dot-e{background:var(--mud-palette-secondary)}

/* skeletons */
@keyframes ps-shimmer{0%{background-position:100% 50%}100%{background-position:0 50%}}
.ps-skel{border-radius:var(--ps-radius);background:linear-gradient(90deg,color-mix(in srgb,var(--mud-palette-text-primary) 6%,transparent) 25%,color-mix(in srgb,var(--mud-palette-text-primary) 12%,transparent) 37%,color-mix(in srgb,var(--mud-palette-text-primary) 6%,transparent) 63%);background-size:400% 100%;animation:ps-shimmer 1.4s ease infinite}
.ps-skel-card{height:74px}
.ps-skel-row{height:48px;margin-top:10px}

/* ---------- toolbars, filters, badges ---------- */
.ps-toolbar{display:flex;flex-wrap:wrap;align-items:center;gap:10px;margin:16px 0 12px}
.ps-toolbar .ps-search{flex:1 1 240px;min-width:0}
.ps-select{height:40px;padding:0 12px;border:1px solid var(--mud-palette-lines-default);border-radius:var(--ps-radius);background:var(--mud-palette-surface);color:var(--mud-palette-text-primary);font:inherit;font-size:.875rem;min-width:0;max-width:100%}
.ps-seg-group{display:inline-flex;gap:2px;padding:3px;max-width:100%;overflow-x:auto;border:1px solid var(--mud-palette-lines-default);border-radius:calc(var(--ps-radius) + 2px);background:var(--mud-palette-surface)}
.ps-seg-group.is-full{display:flex;width:100%}
.ps-seg-group.is-full .ps-seg{flex:1}
.ps-seg{padding:7px 12px;border:0;border-radius:var(--ps-radius);background:transparent;color:var(--mud-palette-text-secondary);font:inherit;font-size:.8125rem;font-weight:500;white-space:nowrap;cursor:pointer}
.ps-seg.is-on{background:color-mix(in srgb,var(--mud-palette-primary) 14%,transparent);color:var(--mud-palette-primary);font-weight:600}
.ps-period{display:flex;gap:8px}
.ps-badge{display:inline-block;padding:2px 9px;border-radius:999px;font-size:.6875rem;font-weight:700;letter-spacing:.02em;white-space:nowrap}
.ps-badge-ok{background:color-mix(in srgb,var(--mud-palette-success) 16%,transparent);color:var(--mud-palette-success)}
.ps-badge-low{background:color-mix(in srgb,var(--mud-palette-warning) 20%,transparent);color:var(--mud-palette-warning)}
.ps-badge-out{background:color-mix(in srgb,var(--mud-palette-error) 16%,transparent);color:var(--mud-palette-error)}
.ps-meter{height:6px;border-radius:999px;overflow:hidden;background:color-mix(in srgb,var(--mud-palette-text-primary) 10%,transparent)}
.ps-meter>i{display:block;height:100%;border-radius:inherit;background:var(--mud-palette-success)}
.ps-meter.is-low>i{background:var(--mud-palette-warning)}
.ps-meter.is-out>i{background:var(--mud-palette-error)}

/* ---------- tables and lists ---------- */
.ps-tablewrap{overflow-x:auto;border:1px solid var(--mud-palette-lines-default);border-radius:var(--ps-radius);background:var(--mud-palette-surface);box-shadow:var(--ps-shadow)}
.ps-tablewrap .mud-table{background:transparent;box-shadow:none}
.ps-cell-main{display:flex;flex-direction:column;min-width:160px}
.ps-cell-main b{font-weight:600}
.ps-cell-sub{color:var(--mud-palette-text-secondary);font-size:.75rem}
.ps-stock{display:flex;flex-direction:column;gap:4px;min-width:120px}
.ps-stock span{font-size:.8125rem;font-variant-numeric:tabular-nums}
.ps-actions{display:flex;justify-content:flex-end;white-space:nowrap}
.ps-amount{display:flex;flex-direction:column;align-items:flex-end;gap:4px;flex:none}
.ps-amount b{font-variant-numeric:tabular-nums}
.ps-mlist{display:none;flex-direction:column;gap:10px}
.ps-mcard{display:flex;flex-direction:column;gap:10px;padding:12px 14px;border:1px solid var(--mud-palette-lines-default);border-radius:var(--ps-radius);background:var(--mud-palette-surface);box-shadow:var(--ps-shadow)}
.ps-mcard-top{display:flex;align-items:flex-start;justify-content:space-between;gap:10px}
.ps-mcard .ps-cell-main{min-width:0}
.ps-mcard-grid{display:grid;grid-template-columns:repeat(3,1fr);gap:8px}
.ps-mcard-grid>div{display:flex;flex-direction:column;min-width:0}
.ps-mcard-grid b{overflow:hidden;font-size:.875rem;font-weight:600;white-space:nowrap;text-overflow:ellipsis}
.ps-empty{display:flex;flex-direction:column;align-items:center;gap:10px;padding:40px 16px;text-align:center;color:var(--mud-palette-text-secondary);border:1px dashed var(--mud-palette-lines-default);border-radius:var(--ps-radius);background:var(--mud-palette-surface)}
.ps-empty-inline{padding:24px;text-align:center;color:var(--mud-palette-text-secondary)}
.ps-showmore{width:100%;height:44px;margin-top:6px;border:1px dashed var(--mud-palette-lines-default);border-radius:var(--ps-radius);background:transparent;color:var(--mud-palette-primary);font:inherit;font-size:.875rem;font-weight:700;cursor:pointer}
.ps-group{margin-top:16px}
.ps-group-head{display:flex;align-items:center;gap:10px;margin-bottom:8px}
.ps-group-head h2{margin:0;font-size:.9375rem;font-weight:700;letter-spacing:.01em}
.ps-rowlist{overflow:hidden;border:1px solid var(--mud-palette-lines-default);border-radius:var(--ps-radius);background:var(--mud-palette-surface);box-shadow:var(--ps-shadow)}
.ps-row{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:10px 14px;border-bottom:1px solid var(--mud-palette-lines-default)}
.ps-row:last-child{border-bottom:0}
.ps-row.is-off{opacity:.5}
.ps-row .ps-cell-main{min-width:0}
.ps-row-right{display:flex;align-items:center;gap:10px;flex:none}
.ps-breakdown{display:flex;flex-direction:column;gap:2px;margin-top:6px}
.ps-bar{display:grid;grid-template-columns:minmax(90px,160px) 1fr auto;align-items:center;gap:10px;width:100%;padding:6px 8px;border:0;border-radius:var(--ps-radius);background:transparent;color:inherit;font:inherit;font-size:.8125rem;text-align:left;cursor:pointer}
.ps-bar:hover,.ps-bar.is-on{background:color-mix(in srgb,var(--mud-palette-primary) 9%,transparent)}
.ps-bar .ps-meter{height:8px}
.ps-bar-name{overflow:hidden;white-space:nowrap;text-overflow:ellipsis}
.ps-bar-static{cursor:default}
.ps-bar-static:hover{background:transparent}

/* report tables */
.ps-scroll{overflow-x:auto}
.ps-table{width:100%;border-collapse:collapse;font-size:.875rem;font-variant-numeric:tabular-nums}
.ps-table th,.ps-table td{padding:9px 12px;text-align:left;white-space:nowrap;border-bottom:1px solid var(--mud-palette-lines-default)}
.ps-table th{font-size:.6875rem;font-weight:600;letter-spacing:.04em;text-transform:uppercase;color:var(--mud-palette-text-secondary)}
.ps-table .num{text-align:right}
.ps-table tr.is-zero td{opacity:.55}
.ps-table tfoot td{border-top:2px solid var(--mud-palette-lines-default);border-bottom:0;font-weight:700}
.ps-pick tbody tr{cursor:pointer}
.ps-pick tbody tr:hover td{background:color-mix(in srgb,var(--mud-palette-text-primary) 5%,transparent)}
.ps-pick tr.is-sel td{background:color-mix(in srgb,var(--mud-palette-primary) 13%,transparent);font-weight:600}

/* ---------- forms and dialogs ---------- */
.ps-field{display:flex;flex-direction:column;gap:4px;min-width:0}
.ps-field>label{font-size:.75rem;font-weight:500;color:var(--mud-palette-text-secondary)}
.ps-input,.ps-field .ps-select{width:100%;height:40px;padding:0 12px;border:1px solid var(--mud-palette-lines-default);border-radius:var(--ps-radius);background:var(--mud-palette-surface);color:var(--mud-palette-text-primary);font:inherit;font-size:.875rem}
.ps-input:focus,.ps-select:focus{outline:2px solid color-mix(in srgb,var(--mud-palette-primary) 55%,transparent);outline-offset:-1px;border-color:var(--mud-palette-primary)}
.ps-check{display:flex;align-items:center;gap:8px;font-size:.875rem;cursor:pointer}
.ps-check input{width:18px;height:18px;accent-color:var(--mud-palette-primary)}
.ps-checks{display:flex;flex-wrap:wrap;gap:16px;margin:12px 0}
.ps-total{display:flex;align-items:center;justify-content:space-between;padding:10px 14px;border-radius:var(--ps-radius);background:color-mix(in srgb,var(--mud-palette-primary) 10%,transparent);font-size:1.0625rem;font-weight:700;font-variant-numeric:tabular-nums}
.ps-total span:first-child{font-size:.8125rem;font-weight:500;color:var(--mud-palette-text-secondary)}

/* ---------- costing ---------- */
.ps-cards{display:grid;grid-template-columns:repeat(auto-fill,minmax(290px,1fr));gap:12px}
.ps-ccard{display:flex;flex-direction:column;gap:10px}
.ps-ccard-head{display:flex;align-items:center;justify-content:space-between;gap:8px;color:inherit;text-decoration:none}
.ps-ccard-head b{font-size:1rem}
.ps-section-title{display:flex;align-items:center;justify-content:space-between;margin-bottom:6px}
.ps-section-title b{font-size:.9375rem}
.ps-line{display:grid;grid-template-columns:minmax(0,1fr) 110px 130px 40px;gap:8px;align-items:center;padding:8px 0;border-bottom:1px dashed var(--mud-palette-lines-default)}
.ps-line-op{grid-template-columns:minmax(0,1fr) 140px 40px}
.ps-line-calc{text-align:right;font-size:.8125rem;line-height:1.3;color:var(--mud-palette-text-secondary);font-variant-numeric:tabular-nums}
.ps-line-calc b{color:var(--mud-palette-text-primary)}
.ps-sum{display:flex;justify-content:space-between;gap:10px;padding:6px 0;font-size:.875rem}
.ps-sum.is-total{margin-top:4px;padding-top:10px;border-top:1px solid var(--mud-palette-lines-default);font-size:1.0625rem;font-weight:700}
.ps-costbar{display:none}

/* ---------- settings ---------- */
.ps-tabs{display:flex;gap:6px;width:max-content;max-width:100%;margin-bottom:14px;padding:5px;overflow-x:auto;border:1px solid var(--mud-palette-lines-default);border-radius:999px;background:var(--mud-palette-surface)}
.ps-tab{display:inline-flex;align-items:center;gap:7px;height:38px;padding:0 16px;border:0;border-radius:999px;background:transparent;color:var(--mud-palette-text-secondary);font:inherit;font-size:.875rem;font-weight:600;white-space:nowrap;cursor:pointer}
.ps-tab.is-on{background:var(--mud-palette-primary);color:var(--mud-palette-primary-text)}
.ps-help{margin:0 0 12px;color:var(--mud-palette-text-secondary);font-size:.8125rem;line-height:1.55}
.ps-filebtn{position:relative;display:inline-flex;align-items:center;gap:8px;height:42px;padding:0 18px;border:1px dashed color-mix(in srgb,var(--mud-palette-primary) 65%,transparent);border-radius:var(--ps-radius);background:color-mix(in srgb,var(--mud-palette-primary) 6%,transparent);color:var(--mud-palette-primary);font-size:.875rem;font-weight:700;cursor:pointer}
.ps-filebtn:hover{background:color-mix(in srgb,var(--mud-palette-primary) 11%,transparent)}
.ps-hidden{position:absolute;width:1px;height:1px;overflow:hidden;opacity:0;pointer-events:none}
.ps-groups{display:flex;flex-wrap:wrap;gap:6px;margin-bottom:12px}
.ps-chipbtn{height:34px;padding:0 14px;border:1px solid var(--mud-palette-lines-default);border-radius:999px;background:var(--mud-palette-surface);color:var(--mud-palette-text-secondary);font:inherit;font-size:.8125rem;font-weight:600;cursor:pointer}
.ps-chipbtn.is-on{border-color:transparent;background:var(--mud-palette-primary);color:var(--mud-palette-primary-text)}
.ps-addrow{display:flex;gap:8px;margin-bottom:8px}
.ps-litem{display:flex;align-items:center;gap:4px;padding:5px 2px;border-bottom:1px solid var(--mud-palette-lines-default)}
.ps-litem:last-child{border-bottom:0}
.ps-litem.is-off .ps-litem-name{text-decoration:line-through;opacity:.45}
.ps-litem-name{flex:1;min-width:0;overflow:hidden;padding-left:6px;font-size:.9rem;font-weight:500;text-overflow:ellipsis}
.ps-swatches{display:flex;flex-wrap:wrap;gap:8px}
.ps-swatch{width:28px;height:28px;border:2px solid transparent;border-radius:50%;cursor:pointer;outline:0}
.ps-swatch.is-on{border-color:var(--mud-palette-text-primary);box-shadow:0 0 0 2px var(--mud-palette-surface) inset}
.ps-swatch-lg{width:40px;height:40px}
.ps-colors{display:flex;flex-wrap:wrap;gap:18px;margin:16px 0}
.ps-color{width:48px;height:38px;padding:2px;border:1px solid var(--mud-palette-lines-default);border-radius:10px;background:var(--mud-palette-surface);cursor:pointer}
.ps-range{width:100%;accent-color:var(--mud-palette-primary)}
.ps-form-actions{display:flex;justify-content:flex-end;margin-top:14px}
.ps-danger{border-color:color-mix(in srgb,var(--mud-palette-error) 45%,transparent)}
.ps-code{display:block;padding:6px 10px;margin-bottom:6px;border-radius:8px;background:color-mix(in srgb,var(--mud-palette-text-primary) 7%,transparent);font:.8125rem ui-monospace,Menlo,Consolas,monospace;word-break:break-all}

/* ---------- Blazor error bar ---------- */
#blazor-error-ui{color-scheme:light only;background:lightyellow;color:#000;bottom:0;box-shadow:0 -1px 2px rgba(0,0,0,.2);display:none;left:0;padding:.6rem 1.25rem .7rem;position:fixed;width:100%;z-index:1000}
#blazor-error-ui .dismiss{cursor:pointer;position:absolute;right:.75rem;top:.5rem}

/* ---------- tablet: icon rail ---------- */
@media (min-width:600px) and (max-width:1199.98px){
  .ps-shell,.ps-shell.is-collapsed{grid-template-columns:var(--ps-rail-w) minmax(0,1fr)}
  .ps-sb :is(.ps-sb-name,.ps-nl-text,.ps-sb-label,.ps-sb-today,.ps-sb-collapse){display:none}
  .ps-sb .ps-nl{justify-content:center;padding:6px}
  .ps-sb .ps-sb-brand{justify-content:center;padding-inline:0}
  .ps-sb .ps-nl-badge{position:absolute;top:1px;right:6px;min-width:16px;height:16px;padding:0 4px;font-size:.5625rem}
}
@media (min-width:1200px){.ps-content{padding:24px}}
@media (max-width:1199.98px){
  .ps-col-lg{display:none}
  .ps-s8{grid-column:span 12}
  .ps-s4{grid-column:span 6}
  .ps-sticky{position:static}
}

/* ---------- phone ---------- */
@media (max-width:599.98px){
  .ps-shell,.ps-shell.is-collapsed{grid-template-columns:minmax(0,1fr)}
  .ps-sb,.ps-hide-phone{display:none!important}
  .ps-pill{display:flex}
  .ps-hdr{padding:0 12px}
  .ps-hdr-brand{display:block}
  .ps-hdr-title span{display:none}
  .ps-hdr-title b{font-size:1rem}
  .ps-content{padding:12px 12px calc(var(--ps-bottom-h) + env(safe-area-inset-bottom) + 16px)}
  .ps-title{font-size:1.25rem}
  .ps-s4{grid-column:span 12}
  .ps-hero{flex-direction:column;align-items:flex-start;padding:18px}
  .ps-hero-title{font-size:1.4rem}
  .ps-hero-side{width:100%}
  .ps-tablewrap{display:none}
  .ps-mlist{display:flex}
  .ps-toolbar .ps-select,.ps-toolbar .ps-seg-group,.ps-toolbar .ps-period{flex:1 1 100%}
  .ps-seg{flex:1}
  .ps-input,.ps-field .ps-select{font-size:16px}
  .mud-input>input.mud-input-root,.mud-input>textarea.mud-input-root{font-size:16px}
  .ps-bar{grid-template-columns:90px 1fr auto}
  .ps-row{padding:10px 12px}
  .ps-row-right{flex-direction:column;align-items:flex-end;gap:0}
  .ps-chart{gap:3px}
  .ps-chart-bars{height:120px}
  .ps-line{grid-template-columns:minmax(0,1fr) 96px 40px}
  .ps-line .ps-line-main{grid-column:1/-1}
  .ps-line-op{grid-template-columns:minmax(0,1fr) 110px 40px}
  .ps-has-costbar{padding-bottom:72px}
  .ps-costbar{display:flex;justify-content:space-between;gap:12px;position:fixed;left:8px;right:8px;z-index:25;bottom:calc(var(--ps-bottom-h) + env(safe-area-inset-bottom) + 8px);padding:10px 14px;border:1px solid var(--mud-palette-lines-default);border-radius:var(--ps-radius);background:var(--mud-palette-surface);box-shadow:0 8px 24px rgba(0,0,0,.18);font-size:.875rem}
  .mud-dialog-container{align-items:flex-end}
  .mud-dialog{margin:0!important;width:100%!important;max-width:100%!important;max-height:92dvh;border-radius:calc(var(--ps-radius) + 6px) calc(var(--ps-radius) + 6px) 0 0}
}

/* ---------- Android app: keep rendering cheap, hide pill under the keyboard ---------- */
.ps-native{--ps-shadow:0 1px 2px rgba(16,24,40,.06);background-attachment:scroll}
.ps-native :is(.ps-hdr,.ps-pill){backdrop-filter:none!important}
.ps-native .ps-hdr{background:var(--mud-palette-background)}
.ps-native .ps-pill{background:var(--mud-palette-surface)}
.ps-native .ps-content>*{animation-duration:.16s}
.ps-kb .ps-pill,.ps-kb .ps-costbar{display:none!important}

@media (prefers-reduced-motion:reduce){.ps-content>*,.ps-skel{animation:none}}

/* ---------- print (Reports) ---------- */
@media print{
  .ps-sb,.ps-hdr,.ps-pill,.ps-noprint,#blazor-error-ui{display:none!important}
  .ps-shell{display:block}
  .ps-content{max-width:none;padding:0}
  .ps-content>*{animation:none}
  body{background:#fff!important;color:#000!important}
  .ps-card{background:#fff!important;color:#000!important;border-color:#ccc!important;break-inside:avoid}
  .ps-dash{display:block}
  .ps-dash>*{margin-bottom:10px}
}
'@
Remove-Safe "$shared\wwwroot\app.css"
Remove-Safe "$shared\wwwroot\theme.css"

Write-File "$shared\wwwroot\app.js" @'
window.psDownload = (filename, content) => {
  const blob = new Blob([content], { type: 'text/csv;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url; a.download = filename;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
};

window.psDownloadStream = async (filename, streamRef) => {
  const buffer = await streamRef.arrayBuffer();
  const blob = new Blob([buffer], { type: 'application/octet-stream' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url; a.download = filename;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
};

window.psPrint = () => window.print();
window.psBack = () => history.back();

// hide the floating pill while the on-screen keyboard is up
(() => {
  let t;
  const field = 'input:not([type=checkbox]):not([type=radio]):not([type=range]):not([type=color]):not([type=file]),textarea,select';
  addEventListener('focusin', e => {
    if (e.target && e.target.matches && e.target.matches(field)) {
      clearTimeout(t);
      document.body.classList.add('ps-kb');
    }
  });
  addEventListener('focusout', () => {
    t = setTimeout(() => document.body.classList.remove('ps-kb'), 150);
  });
})();
'@

# _Imports.razor belongs at the PROJECT ROOT (applies to every .razor file, and Visual Studio's Razor tooling finds it)
Write-File "$shared\_Imports.razor" @'
@using System.Net.Http
@using System.Net.Http.Json
@using Microsoft.AspNetCore.Components
@using Microsoft.AspNetCore.Components.Forms
@using Microsoft.AspNetCore.Components.Routing
@using Microsoft.AspNetCore.Components.Web
@using Microsoft.AspNetCore.Components.Web.Virtualization
@using Microsoft.EntityFrameworkCore
@using Microsoft.JSInterop
@using MudBlazor
@using PrintShop.Components
@using PrintShop.Components.Dialogs
@using PrintShop.Components.Layout
@using PrintShop.Components.Shared
@using PrintShop.Data
@using PrintShop.Data.Entities
@using PrintShop.Services
'@
Remove-Safe "$shared\Components\_Imports.razor"
Remove-Safe "$shared\Components\App.razor"
Remove-Safe "$shared\Components\Pages\Error.razor"

# =====================================================================
Write-Host "`n[2/5] Web project"
# =====================================================================
Remove-Safe "$web\wwwroot\app.css"
Remove-Safe "$web\wwwroot\theme.css"
Remove-Safe "$web\wwwroot\app.js"

Write-File "$web\Components\_Imports.razor" @'
@using System.Net.Http
@using Microsoft.AspNetCore.Components
@using Microsoft.AspNetCore.Components.Routing
@using Microsoft.AspNetCore.Components.Web
@using static Microsoft.AspNetCore.Components.Web.RenderMode
@using Microsoft.JSInterop
'@

$appRazor = "$web\Components\App.razor"
if (Test-Path $appRazor) {
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in Get-Content $appRazor) {
        if ($line -match '<link[^>]*(app|theme|ps)\.css') { continue }
        if ($line -match '<script[^>]*app\.js') { continue }
        if ($line -match '<HeadOutlet') { $out.Add('    <link rel="stylesheet" href="_content/PrintShop.Shared/ps.css?v=3" />') }
        if ($line -match '</body>') { $out.Add('    <script src="_content/PrintShop.Shared/app.js"></script>') }
        $out.Add($line)
    }
    [System.IO.File]::WriteAllLines($appRazor, $out, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  patched Components\App.razor (one stylesheet: ps.css)"
} else {
    Write-Host "  (!) $appRazor not found" -ForegroundColor Yellow
}

# =====================================================================
Write-Host "`n[3/5] Android project"
# =====================================================================
foreach ($d in 'iOS', 'MacCatalyst', 'Windows', 'Tizen') { Remove-Safe "$maui\Platforms\$d" }
Remove-Safe "$maui\Components"
Remove-Safe "$maui\wwwroot\css"
Get-ChildItem $maui -Recurse -File -Filter *.xml.xml | Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' } | ForEach-Object { Remove-Safe $_.FullName }

Write-File "$maui\PrintShop.Maui.csproj" @'
<Project Sdk="Microsoft.NET.Sdk.Razor">

	<PropertyGroup>
		<TargetFrameworks>net9.0-android</TargetFrameworks>
		<OutputType>Exe</OutputType>
		<RootNamespace>PrintShop.Maui</RootNamespace>
		<UseMaui>true</UseMaui>
		<SingleProject>true</SingleProject>
		<ImplicitUsings>enable</ImplicitUsings>
		<Nullable>enable</Nullable>
		<EnableDefaultCssItems>false</EnableDefaultCssItems>

		<ApplicationTitle>PrintShop</ApplicationTitle>
		<!-- lowercase; choose once and NEVER change it later: it is the app's identity for updates -->
		<ApplicationId>com.printshop.app</ApplicationId>
		<ApplicationDisplayVersion>1.0.0</ApplicationDisplayVersion>
		<ApplicationVersion>1</ApplicationVersion>
		<SupportedOSPlatformVersion>24.0</SupportedOSPlatformVersion>

		<!-- EF Core and MudBlazor use reflection: do not trim them away -->
		<PublishTrimmed>false</PublishTrimmed>
		<AndroidEnableProfiledAot>false</AndroidEnableProfiledAot>
	</PropertyGroup>

	<PropertyGroup Condition="'$(Configuration)' == 'Release'">
		<AndroidPackageFormat>apk</AndroidPackageFormat>
		<RuntimeIdentifier>android-arm64</RuntimeIdentifier>
	</PropertyGroup>

	<ItemGroup>
		<MauiIcon Include="Resources\AppIcon\appicon.svg" ForegroundFile="Resources\AppIcon\appiconfg.svg" Color="#0F766E" />
		<MauiSplashScreen Include="Resources\Splash\splash.svg" Color="#0F766E" BaseSize="128,128" />
		<MauiImage Include="Resources\Images\*" />
		<MauiFont Include="Resources\Fonts\*" />
		<MauiAsset Include="Resources\Raw\**" LogicalName="%(RecursiveDir)%(Filename)%(Extension)" />
	</ItemGroup>

	<ItemGroup>
		<PackageReference Include="Microsoft.Maui.Controls" Version="$(MauiVersion)" />
		<PackageReference Include="Microsoft.AspNetCore.Components.WebView.Maui" Version="$(MauiVersion)" />
		<PackageReference Include="Microsoft.Extensions.Logging.Debug" Version="9.0.*" />
	</ItemGroup>

	<ItemGroup>
		<ProjectReference Include="..\PrintShop.Shared\PrintShop.Shared.csproj" />
	</ItemGroup>

</Project>
'@

Write-File "$maui\Resources\AppIcon\appicon.svg" @'
<svg xmlns="http://www.w3.org/2000/svg" width="456" height="456" viewBox="0 0 456 456"><rect width="456" height="456" fill="#0F766E"/></svg>
'@
Write-File "$maui\Resources\AppIcon\appiconfg.svg" @'
<svg xmlns="http://www.w3.org/2000/svg" width="456" height="456" viewBox="0 0 456 456"><g transform="translate(74.4 68) scale(3.2)"><path d="M30 34h36v-8H30zM24 38h48a6 6 0 0 1 6 6v20H66v10H30V64H18V44a6 6 0 0 1 6-6zm12 22v8h24v-8z" fill="#FFFFFF"/></g></svg>
'@
Write-File "$maui\Resources\Splash\splash.svg" @'
<svg xmlns="http://www.w3.org/2000/svg" width="456" height="456" viewBox="0 0 456 456"><rect width="456" height="456" fill="#0F766E"/><g transform="translate(74.4 68) scale(3.2)"><path d="M30 34h36v-8H30zM24 38h48a6 6 0 0 1 6 6v20H66v10H30V64H18V44a6 6 0 0 1 6-6zm12 22v8h24v-8z" fill="#FFFFFF"/></g></svg>
'@

Write-File "$maui\wwwroot\index.html" @'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover" />
    <title>PrintShop</title>
    <base href="/" />
    <link href="_content/MudBlazor/MudBlazor.min.css" rel="stylesheet" />
    <link href="_content/PrintShop.Shared/ps.css?v=3" rel="stylesheet" />
</head>
<body class="ps-native">
    <div id="app">Loading…</div>

    <div id="blazor-error-ui">
        An unhandled error has occurred.
        <a href="." class="reload">Reload</a>
        <span class="dismiss">🗙</span>
    </div>

    <script src="_framework/blazor.webview.js" autostart="false"></script>
    <script src="_content/MudBlazor/MudBlazor.min.js"></script>
    <script src="_content/PrintShop.Shared/app.js"></script>
</body>
</html>
'@

Write-File "$maui\MainPage.xaml" @'
<?xml version="1.0" encoding="utf-8" ?>
<ContentPage xmlns="http://schemas.microsoft.com/dotnet/2021/maui"
             xmlns:x="http://schemas.microsoft.com/winfx/2009/xaml"
             xmlns:shared="clr-namespace:PrintShop.Components;assembly=PrintShop.Shared"
             xmlns:web="clr-namespace:Microsoft.AspNetCore.Components.Web;assembly=Microsoft.AspNetCore.Components.Web"
             x:Class="PrintShop.Maui.MainPage">

    <BlazorWebView x:Name="blazorWebView" HostPage="wwwroot/index.html">
        <BlazorWebView.RootComponents>
            <RootComponent Selector="#app" ComponentType="{x:Type shared:Routes}" />
            <RootComponent Selector="head::after" ComponentType="{x:Type web:HeadOutlet}" />
        </BlazorWebView.RootComponents>
    </BlazorWebView>

</ContentPage>
'@

Write-File "$maui\MainPage.xaml.cs" @'
using Microsoft.AspNetCore.Components;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.JSInterop;
using Microsoft.Maui.ApplicationModel;

namespace PrintShop.Maui;

public partial class MainPage : ContentPage
{
    public MainPage() => InitializeComponent();

    // Android Back goes back inside the app; from the dashboard it just minimises
    protected override bool OnBackButtonPressed()
    {
        _ = blazorWebView.TryDispatchAsync(sp =>
        {
            var nav = sp.GetRequiredService<NavigationManager>();
            var atRoot = nav.ToBaseRelativePath(nav.Uri).Split('?', '#')[0].Trim('/').Length == 0;

            if (atRoot)
                MainThread.BeginInvokeOnMainThread(() => Platform.CurrentActivity?.MoveTaskToBack(true));
            else
                _ = sp.GetRequiredService<IJSRuntime>().InvokeVoidAsync("psBack").AsTask();
        });
        return true;
    }
}
'@

$crash = ''
if (Test-Path "$shared\Services\CrashLog.cs") {
    $crash = @'
        CrashLog.Init(FileSystem.AppDataDirectory);
        AppDomain.CurrentDomain.UnhandledException += (_, e) => CrashLog.Write("UnhandledException", (Exception)e.ExceptionObject);
        TaskScheduler.UnobservedTaskException += (_, e) => { CrashLog.Write("UnobservedTask", e.Exception); e.SetObserved(); };
'@
}

$program = @'
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;
using MudBlazor.Services;
using PrintShop.Data;
using PrintShop.Services;

namespace PrintShop.Maui;

public static class MauiProgram
{
    public static MauiApp CreateMauiApp()
    {
        SQLitePCL.Batteries_V2.Init();   // make sure the native SQLite library is loaded on Android

        var builder = MauiApp.CreateBuilder();
//CRASHLOG//
        builder.UseMauiApp<App>();

        builder.Services.AddMauiBlazorWebView();
#if DEBUG
        builder.Services.AddBlazorWebViewDeveloperTools();
        builder.Logging.AddDebug();
#endif

        builder.Services.AddMudServices(config =>
        {
            config.SnackbarConfiguration.PositionClass = MudBlazor.Defaults.Classes.Position.TopCenter;
            config.SnackbarConfiguration.VisibleStateDuration = 3000;
        });

        // the database lives in the app's private storage (kept on app updates, removed on uninstall)
        var dbFile = Path.Combine(FileSystem.AppDataDirectory, "printshop.db");
        var connectionString = $"Data Source={dbFile}";

        builder.Services.AddSingleton(new DbInfo(connectionString, dbFile));
        builder.Services.AddDbContextFactory<AppDbContext>(o => o.UseSqlite(connectionString));
        builder.Services.AddSingleton<IPlatformService, MauiPlatformService>();
        builder.Services.AddScoped<SettingsService>();
        builder.Services.AddScoped<LookupService>();
        builder.Services.AddScoped<AlertsService>();
        builder.Services.AddScoped<DataService>();
        builder.Services.AddScoped<ExcelImportService>();
        builder.Services.AddScoped<UpdateService>();

        var app = builder.Build();

        // create / upgrade the database before the first screen appears
        var factory = app.Services.GetRequiredService<IDbContextFactory<AppDbContext>>();
        Task.Run(() => DbInit.RunAsync(factory, demo: false)).GetAwaiter().GetResult();

        return app;
    }
}
'@
Write-File "$maui\MauiProgram.cs" ($program.Replace('//CRASHLOG//', $crash.TrimEnd()))

Write-File "$maui\Services\MauiPlatformService.cs" @'
using PrintShop.Services;

namespace PrintShop.Maui;

public sealed class MauiPlatformService : IPlatformService
{
    public bool IsNative => true;
    public string AppVersion => AppInfo.Current.VersionString;
    public string CacheDirectory => FileSystem.CacheDirectory;

    /// <summary>Opens the Android share sheet so you can save to Files/Drive or send via WhatsApp/email.</summary>
    public async Task SaveFileAsync(string fileName, byte[] data, string mimeType)
    {
        var path = Path.Combine(FileSystem.CacheDirectory, fileName);
        await File.WriteAllBytesAsync(path, data);

        await MainThread.InvokeOnMainThreadAsync(() => Share.Default.RequestAsync(new ShareFileRequest
        {
            Title = fileName,
            File = new ShareFile(path, mimeType)
        }));
    }

    public Task PrintAsync() => Task.CompletedTask;

    public Task<bool> InstallApkAsync(string apkPath) => Task.FromResult(ApkInstaller.Install(apkPath));
}
'@

Write-File "$maui\Platforms\Android\ApkInstaller.cs" @'
using Android.Content;
using Android.OS;
using Android.Provider;

namespace PrintShop.Maui;

public static class ApkInstaller
{
    /// <returns>true when the installer was launched; false when the user must first allow "Install unknown apps".</returns>
    public static bool Install(string apkPath)
    {
        var context = Android.App.Application.Context;

        if (Build.VERSION.SdkInt >= BuildVersionCodes.O && !context.PackageManager!.CanRequestPackageInstalls())
        {
            var settings = new Intent(Settings.ActionManageUnknownAppSources,
                Android.Net.Uri.Parse("package:" + context.PackageName));
            settings.AddFlags(ActivityFlags.NewTask);
            context.StartActivity(settings);
            return false;
        }

        var file = new Java.IO.File(apkPath);
        var uri = AndroidX.Core.Content.FileProvider.GetUriForFile(context, context.PackageName + ".updates", file)!;

        var intent = new Intent(Intent.ActionView);
        intent.SetDataAndType(uri, "application/vnd.android.package-archive");
        intent.AddFlags(ActivityFlags.NewTask | ActivityFlags.GrantReadUriPermission);
        context.StartActivity(intent);
        return true;
    }
}
'@

Write-File "$maui\Platforms\Android\AndroidManifest.xml" @'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
	<application android:allowBackup="true" android:icon="@mipmap/appicon" android:roundIcon="@mipmap/appicon_round" android:supportsRtl="true">
		<provider android:name="androidx.core.content.FileProvider"
		          android:authorities="${applicationId}.updates"
		          android:exported="false"
		          android:grantUriPermissions="true">
			<meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/update_paths" />
		</provider>
	</application>
	<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
	<uses-permission android:name="android.permission.INTERNET" />
	<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />
</manifest>
'@

Write-File "$maui\Platforms\Android\Resources\xml\update_paths.xml" @'
<?xml version="1.0" encoding="utf-8"?>
<paths>
	<cache-path name="updates" path="updates/" />
</paths>
'@

# =====================================================================
Write-Host "`n[4/5] Cleaning build output (bin / obj / .vs)"
# =====================================================================
Get-ChildItem $root -Recurse -Directory -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -in 'bin', 'obj', '.vs' } |
    ForEach-Object { Remove-Item $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }

# =====================================================================
Write-Host "`n[5/5] Repository hygiene"
# =====================================================================
$gi = Join-Path $root ".gitignore"
if (-not (Test-Path $gi)) { Write-File $gi "bin/`nobj/`n.vs/`n*.user`n*.keystore`nreleases/`nApp_Data/`n" }

Write-Host "`nDone. Now: open PrintShop.sln in Visual Studio, wait for the NuGet restore to finish, then build." -ForegroundColor Green