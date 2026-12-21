/**
 * Page de suivi ouverte depuis WhatsApp, sans rien installer. Volontairement
 * légère (quelques Ko, aucune bibliothèque) pour les réseaux faibles : la
 * carte est faite de 9 tuiles OpenStreetMap, rafraîchies toutes les 20 s.
 * Aucune donnée n'est écrite dans la page côté serveur : le script la lit
 * en JSON et l'affiche avec textContent.
 */
export function sharePage(nonce: string): string {
  return `<!DOCTYPE html>
<html lang="fr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex">
<title>Suivi en direct · Topp</title>
<style nonce="${nonce}">
*{box-sizing:border-box}body{margin:0;font:16px/1.45 system-ui,sans-serif;color:#1c1712;background:#f7f1e7}
header{padding:16px 18px 10px}h1{margin:0;font-size:22px}p{margin:4px 0;color:#5c5348}
.brand{display:flex;align-items:center;gap:8px;margin-bottom:10px;font-weight:700;font-size:18px}
#map{position:relative;height:56vh;min-height:280px;overflow:hidden;background:#e3d7c3}
#tiles{position:absolute;width:768px;height:768px}#tiles img{position:absolute;width:256px;height:256px;filter:saturate(.35)}
#pin{position:absolute;left:50%;top:50%;width:22px;height:22px;margin:-11px;border-radius:50%;background:#24307a;border:4px solid #fffcf7;box-shadow:0 2px 6px #0006}
#attr{position:absolute;right:4px;bottom:4px;background:#fffcf7cc;font-size:11px;padding:1px 4px}
#attr a{color:#1c1712}.row{display:flex;gap:10px;flex-wrap:wrap;padding:14px 18px}
a.btn{flex:1;min-width:140px;text-align:center;padding:13px;border-radius:14px;background:#1c1712;color:#f7f1e7;text-decoration:none;font-weight:600}
a.alt{background:#eee4d3;color:#1c1712}#end{padding:40px 18px;text-align:center}[hidden]{display:none!important}
footer{padding:18px;text-align:center;font-size:13px;color:#5c5348}footer b{color:#1d7347}
</style></head><body>
<header><div class="brand"><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="30" height="30" aria-hidden="true"><defs><clipPath id="pin"><path d="M256.0 478.0 L126.9 313.1 A164 164 0 1 1 385.1 313.1 Z"/></clipPath></defs><path d="M256.0 478.0 L126.9 313.1 A164 164 0 1 1 385.1 313.1 Z" fill="#24307A"/><g clip-path="url(#pin)"><rect x="0" y="371.4" width="512" height="24.9" fill="#F2B134"/><rect x="0" y="410.5" width="512" height="512" fill="#B54A24"/></g><path d="M256 108.7 L339.6 212 L256 315.3 L172.4 212 Z" fill="#F7F1E7"/><path d="M256 167.7 L292.1 212 L256 256.3 L219.9 212 Z" fill="#1D7347"/></svg>topp</div><h1 id="name">Suivi en direct</h1><p id="when">Chargement…</p><p id="until"></p></header>
<div id="map" hidden><div id="tiles"></div><div id="pin"></div>
<div id="attr">© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a></div></div>
<div class="row" id="links" hidden><a class="btn" id="osm">Ouvrir la carte</a><a class="btn alt" id="gmaps">Itinéraire</a></div>
<div id="end" hidden><h1>Ce lien n’est plus valable</h1><p>Il a expiré ou a été arrêté par son propriétaire.</p></div>
<footer>Une application <b>Pétalia</b></footer>
<script nonce="${nonce}">
(function(){
  var $=function(id){return document.getElementById(id)};
  var data=location.pathname.replace(/\\/$/,'')+'/data',Z=15,timer;
  function tile(lat,lng){var n=Math.pow(2,Z),x=(lng+180)/360*n,r=lat*Math.PI/180;
    return {x:x,y:(1-Math.log(Math.tan(r)+1/Math.cos(r))/Math.PI)/2*n};}
  function draw(p){var t=tile(p.lat,p.lng),tx=Math.floor(t.x),ty=Math.floor(t.y),box=$('tiles'),m=$('map');
    box.textContent='';
    for(var dx=-1;dx<=1;dx++)for(var dy=-1;dy<=1;dy++){var i=new Image();i.alt='';
      i.src='https://tile.openstreetmap.org/'+Z+'/'+(tx+dx)+'/'+(ty+dy)+'.png';
      i.style.left=(dx+1)*256+'px';i.style.top=(dy+1)*256+'px';box.appendChild(i);}
    box.style.left=(m.clientWidth/2-(t.x-tx+1)*256)+'px';box.style.top=(m.clientHeight/2-(t.y-ty+1)*256)+'px';}
  function ago(s){var m=Math.round((Date.now()-new Date(s))/60000);
    return m<2?'à l’instant':m<60?'il y a '+m+' min':'il y a '+Math.floor(m/60)+' h '+String(m%60).padStart(2,'0');}
  function show(d){$('name').textContent=d.name;
    var end=new Date(d.expiresAt);$('until').textContent='Partage actif jusqu’à '+end.toLocaleTimeString('fr-FR',{hour:'2-digit',minute:'2-digit'});
    if(!d.position){$('when').textContent='Pas encore de position.';return;}
    var p=d.position;$('when').textContent='Vu '+ago(p.recordedAt)+(p.speedKmh>=2?', '+Math.round(p.speedKmh)+' km/h':', à l’arrêt');
    $('map').hidden=false;$('links').hidden=false;draw(p);
    $('osm').href='https://www.openstreetmap.org/?mlat='+p.lat+'&mlon='+p.lng+'#map=16/'+p.lat+'/'+p.lng;
    $('gmaps').href='https://www.google.com/maps/dir/?api=1&destination='+p.lat+','+p.lng;}
  function stop(){clearInterval(timer);['map','links'].forEach(function(i){$(i).hidden=true});
    $('when').textContent='';$('until').textContent='';$('end').hidden=false;}
  function load(){fetch(data,{cache:'no-store'}).then(function(r){
      if(r.status===404)return stop();if(!r.ok)throw 0;return r.json().then(show);})
    .catch(function(){$('when').textContent='Connexion difficile, nouvel essai…';});}
  load();timer=setInterval(load,20000);
})();
</script></body></html>`;
}
