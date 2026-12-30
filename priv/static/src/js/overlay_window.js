(function(){
var files=['AGENTS.md','SOUL.md','IDENTITY.md','USER.md','MEMORY.md','TOOLS.md','HEARTBEAT.md'];
document.getElementById('overlay-chips').innerHTML=files.map(function(f,i){return '<span class="fo-chip" style="animation-delay:'+(i*0.35)+'s">'+f+'</span>'}).join('');
function send(body){try{window.ipc.postMessage(body)}catch(e){}}
document.getElementById('overlay-close').addEventListener('click',function(ev){ev.stopPropagation();send('overlay_close')});
document.getElementById('overlay-card').addEventListener('mousedown',function(ev){if(ev.button===0&&!ev.target.closest('button,.fo-cart,.fo-screen'))send('overlay_drag')});
var state='idle';
var deliveryState='—';
var rotating=false;
function feedback(text){var el=document.getElementById('overlay-feedback');if(el)el.innerHTML=row('Last click',text)}
function act(action,extra){
var body=Object.assign({action:action,source:'owner'},extra||{});
lastRouted=action+' → mission core';feedback(action+' sent…');
fetch('/api/v1/mission-control/actions',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(body)}).then(function(r){return r.json()}).then(function(d){
var h=(d.overview||{}).heartbeat||d.heartbeat||{},res=d.result||{},match=res.mode?res:(((d.overview||{}).tabs||{}).match||{});
var extra=d.error?('error '+d.error):d.delivery?('delivery '+d.delivery):'accepted';
if(action==='team_ping_pong')extra+=' · '+(match.mode||'no match')+' · '+((match.hops||[]).length)+' hops · distinct '+(match.distinct_chats==null?'—':match.distinct_chats)+'/4';
if(action==='heartbeat_start')extra+=' · state '+(((h.control||{}).state)||'—')+' · cycle '+(h.cycles==null?'—':h.cycles)+' · pistons fall in chat only with Mission open';
if(action.indexOf('chair_dance')===0){var cd=res.chair_dance||res;extra+=' · dance '+(cd.state||'—')+' · queue '+((cd.queue||[]).length)+' · steps '+((cd.steps||[]).length)+(cd.hold?' · HOLD '+cd.hold.corner:'')}
feedback(action+' → '+extra);poll();
}).catch(function(){feedback(action+' → request failed')});
}
document.getElementById('btn-green').addEventListener('click',function(){send('overlay_mission');if(state==='running'&&deliveryState==='awaiting_surface'){feedback('opening Mission · reports resume in chat');return}feedback('opening Mission, then start…');setTimeout(function(){act('heartbeat_start')},1200)});
document.getElementById('btn-yellow').addEventListener('click',function(){act('heartbeat_pause')});
document.getElementById('btn-red').addEventListener('click',function(){
send('overlay_rotate_stop');rotating=false;document.getElementById('btn-rotate').textContent='Rotate 4';
if(state==='latched')act('emergency_reset_request');
else if(state==='sure')act('emergency_reset');
else act('emergency_stop');
});
document.getElementById('btn-next').addEventListener('click',function(){act('heartbeat_next_game')});
document.getElementById('btn-self').addEventListener('click',function(){act('heartbeat_self_stop')});
document.getElementById('btn-follow').addEventListener('click',function(){act('route_tab',{mode:'follow_command'})});
document.getElementById('btn-split').addEventListener('click',function(){rotating=false;document.getElementById('btn-rotate').textContent='Rotate 4';send('overlay_split');act('split_tabs');feedback('split 4 frameless · corners snapped')});
document.getElementById('btn-rotate').addEventListener('click',function(){rotating=!rotating;this.textContent=rotating?'Stop rotate':'Rotate 4';send('overlay_rotate');feedback(rotating?'rotate 4 → clockwise swing every 6s':'rotate 4 → stopped at current corners')});
document.getElementById('btn-team').addEventListener('click',function(){send('overlay_mission');feedback('opening Mission, then 2v2…');setTimeout(function(){act('team_ping_pong',{text:'2v2 synchronized proof',rounds:1})},1200)});
document.getElementById('btn-chair-start').addEventListener('click',function(){act('chair_dance_start')});
document.getElementById('btn-chair-step').addEventListener('click',function(){act('chair_dance_step')});
document.getElementById('btn-chair-confirm').addEventListener('click',function(){act('chair_dance_confirm',{chats:lastInventory})});
document.getElementById('btn-mission').addEventListener('click',function(){send('overlay_mission')});
var fusionName=null;
document.getElementById('btn-fusion-speedup').addEventListener('click',function(){if(fusionName)act('heartbeat_fusion_speedup',{name:fusionName})});
document.getElementById('btn-collect-fusion').addEventListener('click',function(){if(fusionName)act('heartbeat_collect_fusion',{name:fusionName})});
var lastRouted='—';
var lastInventory=[];
function esc(s){return String(s==null?'—':s).replace(/[&<>"]/g,function(c){return{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]})}
function row(label,value){return '<div><b>'+label+'</b>'+esc(value)+'</div>'}
function poll(){
fetch('/api/v1/mission-control').then(function(r){return r.json()}).then(function(d){
var h=d.heartbeat||{},t=d.tabs||{},c=h.control||{},del=h.delivery||{},p=h.path||{};
var carts=h.batteries||h.cartridges||[];
var active=carts.filter(function(x){return x.active})[0];
state=c.state||(h.running?'running':'idle');
deliveryState=del.state||'—';
document.getElementById('overlay-main').textContent=(active?active.name:'no cartridge seated')+' · cycle '+(h.cycles==null?'—':h.cycles);
document.getElementById('overlay-grid').innerHTML=
row('State',state)+row('Ring',(h.ring==null?'—':h.ring+1)+' · piston '+((h.piston||0)+1)+'/'+(h.pistons_per_ring||6))+
row('Path',(p.path||'—')+' pass '+(p.pass||'—')+'/'+(p.passes_per_path||10))+row('Usage',(h.usage&&h.usage.latest)||'no reading yet')+
row('Delivery',(del.state||'—')+' '+(del.message_seq==null?'—':del.message_seq)+'→'+(del.acknowledged_seq==null?'—':del.acknowledged_seq))+
row('Operating',state==='latched'||state==='sure'?'latched stop · reset is separate from start':del.state==='awaiting_surface'?'Mission closed · reports held':d.surface_open?'internal Mission surface':'external chat')+
row('Tabs',(t.external_count||0)+' external + '+(t.internal_count||0)+' internal')+row('Chats',((t.corners||{}).distinct_chats||0)+'/4 distinct · '+(((t.match||{}).mode)||'no match'))+row('Route',((t.routing||{}).mode||'follow_command')+' → '+((t.routing||{}).selected_tab||'—')+' · '+((t.routing||{}).delivery_gate||'—'))+
row('Event',h.current_event||'—')+row('Fusion',h.fusion_chamber&&h.fusion_chamber.name?('2/2 '+h.fusion_chamber.name+' order '+h.fusion_chamber.target_order+' '+h.fusion_chamber.state):'chamber empty 0/2');
fusionName=h.fusion_chamber&&h.fusion_chamber.name?h.fusion_chamber.name:null;
document.getElementById('btn-fusion-speedup').disabled=!fusionName||h.fusion_chamber.state!=='training';
document.getElementById('btn-collect-fusion').disabled=!fusionName||h.fusion_chamber.state!=='ready';
document.getElementById('overlay-predict').innerHTML=row('Predict',state==='latched'?'latched at held place: red SURE? then reset to idle, green start after':state==='sure'?'reset confirmed next: red Reset to idle, green start after':state==='running'&&del.state==='awaiting_surface'?'running, but no report reaches chat: open Mission':state==='running'?'pause/stop here, report to '+(d.surface_open?'internal Mission':'external chat'):state==='paused'?'continue resumes same cycle':'start begins at held place')+row('Routed',lastRouted);
var green=document.getElementById('btn-green'),yellow=document.getElementById('btn-yellow'),red=document.getElementById('btn-red');
green.textContent=state==='latched'||state==='sure'?'Start after reset':state==='paused'?'Continue':state==='running'&&del.state==='awaiting_surface'?'Open Mission':'Start';
green.disabled=(state==='running'&&del.state!=='awaiting_surface')||state==='latched'||state==='sure';
yellow.disabled=(state!=='running');
red.textContent=state==='latched'?'SURE?':(state==='sure'?'Reset':'Stop');
red.disabled=(state==='idle');
var routing=t.routing||{};
var inv=t.chat_inventory||{},cd=t.chair_dance||{};
lastInventory=inv.chats||[];
document.getElementById('overlay-chats').innerHTML=
row('Chat list',inv.declared?((inv.main_count||0)+' main · '+(inv.side_count||0)+' side · main is not deletable'):'not declared yet')+
row('Seats',((t.corners||{}).distinct_chats||0)+'/4 distinct · duplicates '+(((t.corners||{}).duplicate_chat_ids||[]).join(',')||'none')+' · unassigned '+(((t.corners||{}).unassigned_corners||[]).length))+
row('Chair dance',(cd.state||'idle')+' · queue '+((cd.queue||[]).length)+' · steps '+((cd.steps||[]).length)+(cd.hold?' · HOLD '+cd.hold.corner+' removed '+(cd.hold.removed_chat_id||'—'):''));
document.getElementById('btn-chair-step').disabled=!(cd.state==='ready');
document.getElementById('btn-chair-confirm').disabled=!(cd.state==='holding');
document.getElementById('overlay-screens').innerHTML=(t.tabs||[]).map(function(x){
var selected=routing.selected_tab===x.id;
var corner=((t.corners||{}).screens||[]).filter(function(y){return y.id===x.id})[0]||{};return '<button class="fo-screen'+(selected?' selected':'')+'" data-tab="'+esc(x.id)+'"><div class="name">'+esc(corner.corner||x.id)+(selected?' · selected':'')+'</div><div class="meta">'+esc(corner.team||x.kind)+' · '+esc(corner.agent||x.id)+' · '+(x.bound?'bound':'registered_unbound')+'<br>chat '+(corner.chat_state||'unassigned')+(corner.chat_title?' · '+esc(corner.chat_title):'')+'<br>cycle '+(h.cycles==null?'—':h.cycles)+' · '+(del.state||'—')+' '+(del.message_seq==null?'—':del.message_seq)+'→'+(del.acknowledged_seq==null?'—':del.acknowledged_seq)+'</div></button>';
}).join('');
document.querySelectorAll('.fo-screen').forEach(function(el){
el.addEventListener('click',function(){act('route_tab',{mode:'pinned',tab:el.getAttribute('data-tab')})});
});
document.getElementById('overlay-cartridges').innerHTML=carts.map(function(x,i){
return '<div class="fo-cart'+(x.active?' active':'')+'" data-name="'+esc(x.name)+'" style="animation-delay:'+(i*0.3)+'s"><div class="name"><span class="fo-dot '+esc(x.motion)+'"></span>'+esc(x.name)+'</div><div class="meta">'+esc(x.family)+' · order '+(x.breeding_order==null?x.power:x.breeding_order)+' · tier '+(x.tier==null?'—':x.tier)+' · '+esc(x.motion)+'</div><div class="bar" style="width:'+(x.charge||0)+'%"></div></div>';
}).join('');
document.querySelectorAll('.fo-cart').forEach(function(el){
el.addEventListener('click',function(){act('heartbeat_play_game',{game:el.getAttribute('data-name')})});
});
}).catch(function(){});
}
poll();setInterval(poll,2000);
})();
