// Fixed demo data and original app artwork. No network or persistent storage.
const brand = "<svg width=\"24\" height=\"20\" viewBox=\"0 0 24 20\" fill=\"none\" aria-hidden=\"true\"> <rect x=\"2\" y=\"5\" width=\"10\" height=\"3.5\" rx=\"1.75\" transform=\"rotate(-24 2 5)\" fill=\"#F7B318\"></rect> <rect x=\"9\" y=\"12\" width=\"12\" height=\"3.5\" rx=\"1.75\" transform=\"rotate(-24 9 12)\" fill=\"#F7B318\"></rect> </svg>"
const icons={
 close:'M6 6l12 12M6 18L18 6',prev:'M15 6l-6 6 6 6',next:'M9 6l6 6-6 6',back:'M20 12H4m8-8-8 8 8 8',down:'M5 9l7 7 7-7',up:'M5 15l7-7 7 7',
 watch:'M8 6l1-4h6l1 4M8 18l1 4h6l1-4M10 6h4q4 0 4 4v4q0 4-4 4h-4q-4 0-4-4v-4q0-4 4-4zm9 4v2',
 settings:'M9.8 2h4.4l.6 2.8 2.2 1.3 2.7-.9 2.1 3.6-2.1 2.1v2.2l2.1 2.1-2.1 3.6-2.7-.9-2.2 1.3-.6 2.8H9.8l-.6-2.8L7 17.9l-2.7.9-2.1-3.6 2.1-2.1v-2.2L2.2 8.8l2.1-3.6 2.7.9 2.2-1.3z M15.5 12a3.5 3.5 0 1 1-7 0 3.5 3.5 0 1 1 7 0',
 pen:'M17 3l4 4L8 20l-5 1 1-5zM14 6l4 4',check:'M5 12l4 4 10-10',play:'M8 5v14l11-7z',download:'M12 3v12m-5-5 5 5 5-5M3 15v5h18v-5',guide:'M4 4h6q2 0 2 2 0-2 2-2h6v15h-6q-2 0-2 2 0-2-2-2H4zM12 6v14',
 calendar:'M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2ZM8 3v4m8-4v4M3 10h18m-13 5h.1m3.9 0h.1m3.9 0h.1',
 flip:'M3 13a9 9 0 0 0 15.5 5L21 15m0 5v-5h-5M21 11A9 9 0 0 0 5.5 6L3 9m0-5v5h5',
 star:'M12 3Q13 11 21 12Q13 13 12 21Q11 13 3 12Q11 11 12 3Z',
 chart:'M5 20v-7m7 7V4m7 16V9',
 target:'M20.9 10.5a9 9 0 1 1-7.4-7.4M17 12a5 5 0 1 1-5-5m0 5 5-5m0 0V4l3-2v3h3l-3 2z',
 swap:'M3 8h17l-4-4m5 12H4l4 4'
}
const icon=(k,w=20)=>`<svg aria-hidden="true" width="${w}" height="${w}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="2"><path d="${icons[k]}"/></svg>`
const action=(key,name,symbol,extras='')=>`<button class="circle" data-do="${key}" aria-label="${name}" ${extras}>${icons[symbol]?icon(symbol):symbol}</button>`
const cast=['momo','bunny','capy','shiba','duck','panda','tabby','kai','sunny']
const names=['蹲蹲猴','蹲蹲兔','橘子水豚','吐司柴','泳镜鸭','竹叶熊猫','半醒猫','阿凯','阿阳']
const frame=(i,n='portrait')=>`../../../Phone/Poses/${cast[i]}/${n}.webp`
const presets=[[3,10],[3,20],[4,15],[5,20]]
// Fixed sample date and non-persistent data, separate from personal training history.
const today=new Date(2026,11,27,12)
const totals=new Map([[2,45],[4,60],[5,23],[8,65],[10,34],[12,52],[15,60],[17,46],[19,61],[22,45],[24,57],[26,39],[27,48]])
const total=d=>d.getFullYear()===2026&&d.getMonth()===11?(totals.get(d.getDate())||0):0
const home=document.querySelector('#home'), sheet=document.querySelector('dialog')
const reduce=matchMedia('(prefers-reduced-motion:reduce)')
let selected=today, goal=[3,20], buddy=0, reverse=false
let pending, draft, pick, page='', parentPage=''
const target=()=>goal[0]*goal[1]
const add=(d,n)=>new Date(d.getFullYear(),d.getMonth(),d.getDate()+n,12)
const weekOf=d=>Array.from({length:7},(_,i)=>add(d,i-(d.getDay()+6)%7))
const weekday=d=>'日一二三四五六'[d.getDay()]
const dateText=d=>`${d.getMonth()+1}月${d.getDate()}日`
const fullDate=d=>`${dateText(d)} 周${weekday(d)}`
const dayProps=(d,key,current)=>`data-do="${key}:${+d}" aria-pressed="${+d===+current}" aria-label="${fullDate(d)} ${d>today?'未来日期':`${total(d)}次`}" ${d>today?'disabled':''}`

// A curved track ties the calendar ticket to the companion’s feet.
const track=`<svg class="track" aria-hidden="true" viewBox="0 0 360 445" preserveAspectRatio="none" fill="none">
 <defs>
  <linearGradient id="paint" x2="1" y2=".3"><stop stop-color="white" stop-opacity=".2"/><stop offset="1" stop-color="white" stop-opacity=".83"/></linearGradient>
  <path id="lane" d="M-64 212 C24 363 431 352 454 104"/>
 </defs>
 <use href="#lane" stroke="url(#paint)" stroke-width="101"/>
 <use href="#lane" stroke="white" stroke-opacity=".98" stroke-width="2" transform="translate(0 -38)"/>
 <use href="#lane" stroke="#145858" stroke-opacity=".19" stroke-linecap="round" stroke-width="2" stroke-dasharray="6 7" transform="translate(0 17)"/>
 <use href="#lane" stroke="white" stroke-width="2" transform="translate(0 39)"/>
</svg>`
const sparks=`<svg class="sparks" viewBox="0 0 90 82" fill="#f7b318" aria-hidden="true"><path d="M35 1Q38 31 67 34Q38 37 35 67Q32 37 3 34Q32 31 35 1"/><path d="M72 46Q74 60 87 62Q74 64 72 78Q70 64 57 62Q70 60 72 46"/></svg>`
function front(){
  const n=total(selected),t=target(),isToday=+selected===+today
  const remaining=!n?(isToday?'在手表上开始第一组':'当天没有训练记录'):n===t?'已达标':n>t?`超出目标 ${n-t} 次`:`${isToday?'还差':'差'} ${t-n} 次达标`
  const progress=Array.from({length:goal[0]},(_,i)=>{
    const fill=Math.max(0,Math.min(1,(n-i*goal[1])/goal[1]))
    return `<i class="${fill<1?'partial':''}" style="--fill:${fill*100}%"></i>`
  }).join('')
  return `<div class="paper poster">${track}${sparks}
    <div class="row topline"><strong>${isToday?'今日深蹲':'当日深蹲'}</strong><button class="date" data-do="month">${fullDate(selected)} ${icon('down',14)}</button></div>
    <div class="score" aria-live="polite"><b data-digits="${String(n).length}">${n}</b><span>/ ${t} 次</span></div>
    <button class="pose" data-do="play" aria-label="让${names[buddy]}做一个深蹲"><img draggable="false" src="${frame(buddy,0)}" alt="${names[buddy]}"></button>
    <button class="buddy" data-do="partners" aria-label="切换运动伙伴，当前${names[buddy]}">${names[buddy]}${icon('swap',16)}</button>
    <div class="progress"><div class="row">${n>=t?icon('check',18):''}${remaining}</div><div class="meter" aria-hidden="true">${progress}</div></div>
  </div>
  <footer><button class="edit" data-do="goal"><small>每日目标</small><strong>${goal[0]} 组 × ${goal[1]} 次 ${icon('pen',15)}</strong></button><button class="flip" data-do="flip">${icon('flip',18)}看周报</button></footer>`
}
function report(days){
  const counts=days.map(total),sum=counts.reduce((a,b)=>a+b,0)
  const high=Math.max(1,...counts),met=counts.filter(n=>n>=target()).length
  const range=[days[0],days[6]].map(d=>`${d.getMonth()+1}.${d.getDate()}`).join(' – ')
  return `<div class="paper report">
    <div class="row topline"><strong>训练周报</strong><span>${range}</span></div>
    <div class="stats"><div>累计深蹲<div><b>${sum}</b> 次</div></div><div>训练天数<div><b>${counts.filter(Boolean).length}</b> 天</div></div></div>
    <div class="row readout" aria-live="polite">${fullDate(selected)}<strong>${total(selected)} 次</strong></div>
    <div class="bars seven">${days.map((d,i)=>`<button ${dayProps(d,'bar',selected)}><span class="shaft"><b>${d>today?'–':counts[i]}</b><i class="${counts[i]?'':'zero'}" style="height:${counts[i]*78/high}%"></i></span>周${weekday(d)}</button>`).join('')}</div>
  </div>
  <footer><div class="edit"><small>本周达标</small><strong>${met} 天</strong></div><button class="flip" data-do="flip">${icon('flip',18)}返回正面</button></footer>`
}
function render(motion=0){
  const days=weekOf(selected),focus=document.activeElement?.dataset.do
  home.innerHTML=`<header class="row"><h1>蹲蹲${brand}</h1><button class="watch" data-do="guide">${icon('watch',18)}已连接</button>${action('settings','设置','settings')}</header>
    <div class="deck"><article class="ticket">${reverse?report(days):front()}</article></div>
    <section class="timeline"><div class="row"><button class="month" data-do="month">${selected.getFullYear()}年${selected.getMonth()+1}月 ${icon('up',16)}</button>
    ${+selected===+today?'':`<button class="today" data-do="today">今天</button>`}
    <button class="history" data-do="month">${icon('calendar',17)}月历</button></div>
    <nav class="seven" aria-label="本周记录">${days.map(d=>`<button ${dayProps(d,'day',selected)}><span>周${weekday(d)}</span><b>${d.getDate()}</b><i class="${total(d)>=target()?'met':total(d)?'trained':''}"></i></button>`).join('')}</nav></section>`
  home.querySelector(`[data-do="${focus}"]`)?.focus({preventScroll:true})
  const card=home.querySelector('.ticket')
  if(motion&&!reduce.matches)card.animate([{transform:`translateX(${motion*25}%) rotate(${motion*4}deg)`,opacity:.45},{transform:'none',opacity:1}],{duration:290,easing:'cubic-bezier(.16,.84,.25,1)'})
}
function chooseDay(d){
  if(d>today)return
  const direction=Math.sign(d-selected)
  selected=d;reverse=false;render(direction)
}
let turning=false
async function flip(){
  turning=true
  const before=home.querySelector('.ticket'),dir=reverse?-1:1
  if(!reduce.matches)await before.animate([{transform:'none'},{transform:`rotateY(${90*dir}deg) scale(.95)`}],{duration:155,easing:'ease-in',fill:'forwards'}).finished
  reverse=!reverse;render()
  if(!reduce.matches)await home.querySelector('.ticket').animate([{transform:`rotateY(${-90*dir}deg) scale(.95)`},{transform:'none'}],{duration:190,easing:'ease-out'}).finished
  turning=false
}
function calendar(){
  const y=pending.getFullYear(),m=pending.getMonth(),first=new Date(y,m,1,12)
  const length=new Date(y,m+1,0).getDate(),off=(first.getDay()+6)%7
  const cells=Array.from({length},(_,i)=>{
    const d=add(first,i),n=total(d)
    return `<button ${dayProps(d,'preview',pending)}><b class="${n>=target()?'met':n?'trained':''}">${i+1}</b></button>`
  }).join('')
  return `<div class="row months">${action('prev','上个月','prev')}<strong>${y}年${m+1}月</strong>${action('next','下个月','next',new Date(y,m+1,1)>today?'disabled':'')}</div>
  <div class="seven grid">${[...'一二三四五六日'].map(w=>`<small>${w}</small>`).join('')}${'<span></span>'.repeat(off)}${cells}</div>
  <div class="row summary"><div><strong>${fullDate(pending)}</strong><small>完成 ${total(pending)} / ${target()} 次</small></div><button class="primary" data-do="view">查看运动票</button></div>`
}
function goalEditor(){
  const step=(label,i,max)=>`<div class="row step">${label}${action('less:'+i,'减少'+label,'−',draft[i]===1?'disabled':'')}<b>${draft[i]}</b>${action('more:'+i,'增加'+label,'+',draft[i]===max?'disabled':'')}</div>`
  return `<div class="goalTotal" aria-live="polite"><b>${draft[0]*draft[1]}</b> 次 / 天</div>
    <div class="presets">${presets.map((p,i)=>`<button data-do="preset:${i}" aria-pressed="${p.every((n,j)=>n===draft[j])}">${p.join('×')}</button>`).join('')}</div>
    ${step('每日组数',0,20)}${step('每组次数',1,100)}<button class="primary" data-do="save">完成</button>`
}
function partners(){
  return `<button class="try" data-do="play" aria-label="预览${names[pick]}动作"><img src="${frame(pick,0)}" alt="${names[pick]}">${icon('play')}</button>
    <h3>${names[pick]}</h3><div class="cast">${names.map((name,i)=>`<button data-do="pick:${i}" aria-pressed="${i===pick}"><img src="${frame(i)}" alt="${name}">${i===pick?icon('check',18):''}</button>`).join('')}</div>
    <button class="primary" data-do="save">完成</button>`
}
function settings(){
  return `<button class="item" data-do="partners"><img width="44" src="${frame(buddy)}" alt="">运动伙伴<span>${names[buddy]}</span>${icon('next',16)}</button>
  <div class="item row">${icon('watch')}Apple Watch<span>已连接</span></div>
  <button class="item" data-do="install">${icon('download')}手表安装指南<span>${icon('next',16)}</span></button>
  <button class="item" data-do="guide">${icon('guide')}深蹲计数指南<span>${icon('next',16)}</span></button>
  <p>训练记录默认保存在手表和配对的 iPhone 上。</p>`
}
const panels={
  month:['训练月历',calendar],goal:['每日目标',goalEditor],partners:['运动伙伴',partners],settings:['设置',settings],
  install:['手表安装指南',()=>'<p>在配对的 iPhone 上打开 Watch App，在「我的手表」中找到「蹲蹲」，轻点「安装」。</p><p>安装完成后，在手表上打开「蹲蹲」。</p>'],
  guide:['深蹲计数指南',()=>'<p>首次使用时，在手表上选择「首次校准」。表带贴合，双手靠近胸前，按提示完成 3 次深蹲。</p><p>轻点「开始深蹲」。每次起身稍停，训练结束时核对次数并保存。</p>']
}
function drawSheet(){
  const [title,body]=panels[page], focus=document.activeElement?.dataset.do
  sheet.innerHTML=`<div class="handle"></div><div class="row sheetHead">${parentPage?action('close','返回','back'):''}<h2 id="sheet-title" tabindex="-1" autofocus>${title}</h2>${page==='month'?'<button class="today" data-do="now">今天</button>':''}${!parentPage?action('close','关闭','close'):''}</div>${body()}`
  if(!sheet.open)sheet.showModal()
  else (sheet.querySelector(`[data-do="${focus}"]:enabled`)||sheet.querySelector('[data-do="close"]')).focus({preventScroll:true})
}
function openSheet(next){
  if(next==='month')pending=selected
  if(next==='goal')draft=[...goal]
  if(next==='partners')pick=buddy
  parentPage=page==='settings'?'settings':'';page=next;drawSheet();sheet.scrollTop=0
}
function closeSheet(){
  if(parentPage)return openSheet(parentPage)
  page='';sheet.close()
}
sheet.oncancel=e=>{e.preventDefault();closeSheet()}
function play(){
  const img=document.querySelector(page==='partners'?'.try img':'.pose img'),i=page==='partners'?pick:buddy
  if(img.dataset.running)return
  if(reduce.matches){img.src=frame(i,img.src.endsWith('/16.webp')?0:16);return}
  img.dataset.running='yes'
  const start=performance.now()
  function move(t){
    if(!img.isConnected)return
    const x=Math.max(0,(t-start)/1120)
    if(x>=1){img.src=frame(i,0);delete img.dataset.running;return}
    const n=Math.round(8-8*Math.cos(2*Math.PI*x))
    if(!img.src.endsWith(`/${n}.webp`))img.src=frame(i,n)
    requestAnimationFrame(move)
  }
  requestAnimationFrame(move)
}
let drag,ignoreClick=false
document.addEventListener('click',e=>{
  if(turning||ignoreClick&&e.detail)return
  if(e.target===sheet&&e.clientY<sheet.getBoundingClientRect().top)return closeSheet()
  const btn=e.target.closest('button');if(!btn||btn.disabled)return
  const [key,value]=btn.dataset.do.split(':'),i=Number(value)
  switch(key){
    case 'flip':return flip()
    case 'day':return chooseDay(new Date(i))
    case 'today':return chooseDay(today)
    case 'bar':selected=new Date(i);return render()
    case 'play':return play()
    case 'close':return closeSheet()
    case 'view':closeSheet();return chooseDay(pending)
    case 'preview':pending=new Date(i);break
    case 'now':pending=today;break
    case 'prev':case 'next':{
      const y=pending.getFullYear(),m=pending.getMonth()+(key==='next'?1:-1)
      const d=Math.min(pending.getDate(),new Date(y,m+1,0).getDate())
      pending=new Date(Math.min(+today,+new Date(y,m,d,12)));break
    }
    case 'preset':draft=[...presets[i]];break
    case 'more':draft[i]++;break
    case 'less':draft[i]--;break
    case 'pick':pick=i;break
    case 'save':
      if(page==='goal')goal=draft
      else buddy=pick
      closeSheet();return render()
    default:return openSheet(key)
  }
  drawSheet()
})
// Horizontal pulls browse days; a vertical pull on the date strip opens the calendar.
document.onpointerdown=e=>{
  ignoreClick=false
  const node=e.target.closest('.ticket,.timeline,.handle,.sheetHead')
  if(!node||turning||!e.isPrimary||e.button!==0)return
  drag={node,x:e.clientX,y:e.clientY,id:e.pointerId}
}
document.onpointermove=e=>{
  if(!drag||e.pointerId!==drag.id)return
  const {node,x,y}=drag,dx=e.clientX-x,dy=e.clientY-y
  if(!node.matches('.ticket')||Math.abs(dx)<8||Math.abs(dx)<Math.abs(dy))return
  node.setPointerCapture(e.pointerId);ignoreClick=true
  const dist=dx*(!reverse&&+selected===+today&&dx<0 ? .11 : .52)
  if(!reduce.matches)node.style.transform=`translateX(${dist}px) rotate(${dist*.038}deg)`
}
function release(e){
  if(!drag||e.pointerId!==drag.id)return
  const {node,x,y}=drag,dx=e.clientX-x,dy=e.clientY-y
  drag=null;node.style.transform=''
  if(e.type==='pointercancel')return
  if(node.matches('.ticket')&&Math.abs(dx)>Math.max(40,Math.abs(dy)*1.4)){
    ignoreClick=true
    const step=dx>0?-1:1,d=add(selected,step*(reverse?7:1))
    if(d<=today){selected=d;render(step)}
  }else if(Math.abs(dy)>Math.max(40,Math.abs(dx)*1.2)){
    if(node.matches('.timeline')&&dy<0){ignoreClick=true;openSheet('month')}
    if(node.matches('.handle,.sheetHead')&&dy>0){ignoreClick=true;closeSheet()}
  }
}
document.onpointerup=release;document.onpointercancel=release
document.onkeydown=e=>{
  if(sheet.open||turning||!['ArrowLeft','ArrowRight'].includes(e.key))return
  const d=add(selected,(e.key==='ArrowLeft'?-1:1)*(reverse?7:1))
  if(d<=today){selected=d;render(e.key==='ArrowLeft'?-1:1)}
}
render()
