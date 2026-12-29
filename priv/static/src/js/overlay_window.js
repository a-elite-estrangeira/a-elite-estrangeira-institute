(function(){
var files=['AGENTS.md','SOUL.md','IDENTITY.md','USER.md','MEMORY.md','TOOLS.md','HEARTBEAT.md'];
document.getElementById('overlay-chips').innerHTML=files.map(function(f,i){return '<span class="fo-chip" style="animation-delay:'+(i*0.35)+'s">'+f+'</span>'}).join('');
function send(body){try{window.ipc.postMessage(body)}catch(e){}}
document.getElementById('overlay-close').addEventListener('click',function(ev){ev.stopPropagation();send('overlay_close')});
document.getElementById('overlay-card').addEventListener('mousedown',function(ev){if(ev.button===0&&!ev.target.closest('button,.fo-cart'))send('overlay_drag')});
var state='idle';
function act(action,extra){
var body=Object.assign({action:action,source:'owner'},extra||{});
lastRouted=action+' → mission core';fetch('/api/v1/mission-control/actions',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(body)}).then(function(){poll()}).catch(function(){});
}
document.getElementById('btn-green').addEventListener('click',function(){act('heartbeat_start')});
document.getElementById('btn-yellow').addEventListener('click',function(){act('heartbeat_pause')});
document.getElementById('btn-red').addEventListener('click',function(){
if(state==='latched')act('emergency_reset_request');
else if(state==='sure')act('emergency_reset');
else act('emergency_stop');
});
document.getElementById('btn-next').addEventListener('click',function(){act('heartbeat_next_game')});
document.getElementById('btn-self').addEventListener('click',function(){act('heartbeat_self_stop')});
document.getElementById('btn-mission').addEventListener('click',function(){send('overlay_mission')});
var fusionName=null;
document.getElementById('btn-fusion-speedup').addEventListener('click',function(){if(fusionName)act('heartbeat_fusion_speedup',{name:fusionName})});
document.getElementById('btn-collect-fusion').addEventListener('click',function(){if(fusionName)act('heartbeat_collect_fusion',{name:fusionName})});
var lastRouted='—';
function esc(s){return String(s==null?'—':s).replace(/[&<>"]/g,function(c){return{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]})}
function row(label,value){return '<div><b>'+label+'</b>'+esc(value)+'</div>'}
function poll(){
fetch('/api/v1/mission-control').then(function(r){return r.json()}).then(function(d){
var h=d.heartbeat||{},t=d.tabs||{},c=h.control||{},del=h.delivery||{},p=h.path||{};
var carts=h.batteries||h.cartridges||[];
var active=carts.filter(function(x){return x.active})[0];
state=c.state||(h.running?'running':'idle');
document.getElementById('overlay-main').textContent=(active?active.name:'no cartridge seated')+' · cycle '+(h.cycles==null?'—':h.cycles);
document.getElementById('overlay-grid').innerHTML=
row('State',state)+row('Ring',(h.ring==null?'—':h.ring+1)+' · piston '+((h.piston||0)+1)+'/'+(h.pistons_per_ring||6))+
row('Path',(p.path||'—')+' pass '+(p.pass||'—')+'/'+(p.passes_per_path||10))+row('Station',(p.specialization_station||'—')+'/43')+
row('Delivery',(del.state||'—')+' '+(del.message_seq==null?'—':del.message_seq)+'→'+(del.acknowledged_seq==null?'—':del.acknowledged_seq))+
row('Operating',d.surface_open?'internal surface':'external chat')+
row('Tabs',(t.external_count||0)+' external + '+(t.internal_count||0)+' internal')+
row('Event',h.current_event||'—')+row('Fusion',h.fusion_chamber&&h.fusion_chamber.name?('2/2 '+h.fusion_chamber.name+' order '+h.fusion_chamber.target_order+' '+h.fusion_chamber.state):'chamber empty 0/2');
fusionName=h.fusion_chamber&&h.fusion_chamber.name?h.fusion_chamber.name:null;
document.getElementById('btn-fusion-speedup').disabled=!fusionName||h.fusion_chamber.state!=='training';
document.getElementById('btn-collect-fusion').disabled=!fusionName||h.fusion_chamber.state!=='ready';
document.getElementById('overlay-predict').innerHTML=row('Predict',state==='running'?'pause/stop here, report to '+(d.surface_open?'internal Mission':'external chat'):state==='paused'?'continue resumes same cycle':state==='latched'?'SURE? then reset to idle':'start begins at held place')+row('Routed',lastRouted);
var green=document.getElementById('btn-green'),yellow=document.getElementById('btn-yellow'),red=document.getElementById('btn-red');
green.textContent=state==='paused'?'Continue':'Start';
green.disabled=(state==='running'||state==='latched'||state==='sure');
yellow.disabled=(state!=='running');
red.textContent=state==='latched'?'SURE?':(state==='sure'?'Reset':'Stop');
red.disabled=(state==='idle');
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
