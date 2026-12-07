'use strict';
  // Ana sayfa kütüphane kartları: icon alanı gömülü SVG veya resim URL'si olabilir.
  const HOME_TABS = [
    { id: "history", title: "Daha önce dinlenenler", icon: '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2M4 4v4h4"/></svg>', gradient: "linear-gradient(135deg,#7354c8 0%,#315a9c 100%)" },
    { id: "liked", title: "Beğenilenler", icon: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M20.8 8.7c0 4.1-8.8 10-8.8 10s-8.8-5.9-8.8-10A4.7 4.7 0 0 1 12 6.1a4.7 4.7 0 0 1 8.8 2.6z"/></svg>', gradient: "linear-gradient(135deg,#c64e83 0%,#78304f 100%)" }
  ];
  // Supabase proje bilgileri: mevcut projendeki URL ve publishable key korunmuştur.
  const SUPABASE_URL = 'https://kuprruzewqrptrxbfnbs.supabase.co';
  const SUPABASE_ANON_KEY = 'sb_publishable_SMKkfOgozhI3JcHYSQrtsQ_ive7LRen';
  const $ = (s, root=document) => root.querySelector(s);
  const $$ = (s, root=document) => [...root.querySelectorAll(s)];
  const esc = value => String(value ?? '').replace(/[&<>"']/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[ch]));
  const safeUrl = value => { try { const u = new URL(value, location.href); return ['http:','https:','blob:'].includes(u.protocol) ? u.href : ''; } catch { return ''; } };
  const iconPaths = {
    note:'<path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/>',
    search:'<circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/>',
    message:'<path d="M21 11.5a8.4 8.4 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.4 8.4 0 0 1-3.8-.9L3 21l1.9-5.7a8.4 8.4 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.4 8.4 0 0 1 3.8-.9h.5a8.5 8.5 0 0 1 8 8z"/>',
    settings:'<circle cx="12" cy="12" r="3"/><path d="m19.4 15 .1.1 1.4 1.1-1.4 2.4-1.7-.7a8 8 0 0 1-1.7 1l-.3 1.8h-2.8l-.3-1.8a8 8 0 0 1-1.7-1l-1.7.7-1.4-2.4L5.3 15a8 8 0 0 1 0-2l-1.4-1.1 1.4-2.4 1.7.7a8 8 0 0 1 1.7-1L9 7.4h2.8l.3 1.8a8 8 0 0 1 1.7 1l1.7-.7 1.4 2.4-1.4 1.1a8 8 0 0 1-.1 2z"/>',
    home:'<path d="m3 10 9-7 9 7v10a1 1 0 0 1-1 1h-5v-7H9v7H4a1 1 0 0 1-1-1z"/>',
    compass:'<circle cx="12" cy="12" r="9"/><path d="m16.2 7.8-2.4 6-6 2.4 2.4-6z"/>',
    plus:'<path d="M12 5v14M5 12h14"/>',
    user:'<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>',
    play:'<path d="m8 5 12 7-12 7z"/>',
    pause:'<path d="M8 5h3v14H8zM15 5h3v14h-3z"/>',
    heart:'<path d="M20.8 8.7c0 4.1-8.8 10-8.8 10s-8.8-5.9-8.8-10A4.7 4.7 0 0 1 12 6.1a4.7 4.7 0 0 1 8.8 2.6z"/>',
    next:'<path d="m5 4 10 8-10 8zM19 5v14"/>',
    prev:'<path d="m19 4-10 8 10 8zM5 5v14"/>',
    close:'<path d="m18 6-12 12M6 6l12 12"/>',
    upload:'<path d="M12 16V4m-5 5 5-5 5 5"/><path d="M4 16v4h16v-4"/>',
    spark:'<path d="m12 3 1.9 5.8L20 11l-6.1 2.2L12 19l-1.9-5.8L4 11l6.1-2.2zM19 14l1.1 2.9L23 18l-2.9 1.1L19 22l-1.1-2.9L15 18l2.9-1.1z"/>',
    logout:'<path d="M10 17l5-5-5-5M15 12H3"/><path d="M12 3h7a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-7"/>',
    arrow:'<path d="M5 12h14m-7-7 7 7-7 7"/>',
    clock:'<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    chart:'<path d="M4 19V5m0 14h17M8 15l3-4 3 2 5-7"/>',
    more:'<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>',
    music:'<path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/>'
  };
  const ico = (name, size=20) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" aria-hidden="true">${iconPaths[name] || iconPaths.spark}</svg>`;
  Object.assign(iconPaths,{rewind:'<path d="M11 19 2 12l9-7v14ZM22 19l-9-7 9-7v14Z"/>', 'fast-forward':'<path d="m13 5 9 7-9 7V5ZM2 5l9 7-9 7V5Z"/>',shuffle:'<path d="m18 14 4 4-4 4M18 2l4 4-4 4M2 18h2.5a5 5 0 0 0 4-2l7-10a5 5 0 0 1 4-2H22M2 6h2.5a5 5 0 0 1 4 2l1 1M14 15l1.5 2a5 5 0 0 0 4 2H22"/>',repeat:'<path d="m17 2 4 4-4 4"/><path d="M3 11V9a3 3 0 0 1 3-3h15M7 22l-4-4 4-4"/><path d="M21 13v2a3 3 0 0 1-3 3H3"/>','list-music':'<path d="M16 8h6M16 13h6M16 18h6"/><path d="M4 18V5l8-2v13"/><circle cx="2" cy="18" r="2"/><circle cx="10" cy="16" r="2"/>'});
  $('#brandIcon').innerHTML = ico('note',22);
  $('#messageBtn').innerHTML = ico('message'); $('#settingsBtn').innerHTML = ico('settings');
  $('#navHome').innerHTML = `${ico('home')}<span>Ana sayfa</span>`; $('#navDiscover').innerHTML = `${ico('compass')}<span>Keşfet</span>`; $('#navReels').innerHTML = `${ico('play')}<span>Reels</span>`; $('#navUpload').innerHTML = `${ico('plus')}<span>Yükle</span>`; $('#navProfile').innerHTML = `${ico('user')}<span>Profilim</span>`;
  $('#prevBtn').innerHTML = ico('prev'); $('#nextBtn').innerHTML = ico('next');

  const GENRES=["Pop","Türkçe Pop","Rap","Hip-Hop","Trap","Drill","Arabesk","Damar","Fantezi","Türk Halk Müziği","Türk Sanat Müziği","Anadolu Rock","Rock","Alternatif Rock","Metal","Punk","Elektronik","House","Techno","Trance","R&B","Soul","Jazz","Blues","Lo-fi","Indie","Akustik","Folk","Klasik","Film / Oyun Müzikleri","Reggae","Latin","Afrobeat","Ambient","Chill","Rap / Hip-hop","R&B / Soul","Jazz / Blues","Indie / Alternatif","Akustik / Folk","Diğer"];
  const GENRE_COLORS={"Pop":["#ff7ac8","#7957d5"],"Türkçe Pop":["#ff8b9d","#8d3d78"],"Rap":["#ff9b54","#7b315e"],"Hip-Hop":["#d18a52","#3b315f"],"Trap":["#ed6a46","#45234f"],"Drill":["#8795b9","#252b48"],"Arabesk":["#f0b36d","#713b58"],"Damar":["#c66b72","#3c233d"],"Fantezi":["#e2a4c5","#67416e"],"Türk Halk Müziği":["#c6a66a","#466b4d"],"Türk Sanat Müziği":["#d6bd8c","#635080"],"Anadolu Rock":["#d48a55","#49334b"],"Rock":["#ff6b6b","#522d79"],"Alternatif Rock":["#b76f8d","#303d68"],"Metal":["#a6a6b8","#292638"],"Punk":["#ed654f","#3c283b"],"Elektronik":["#53d8ff","#5140b8"],"House":["#48d7c6","#294a82"],"Techno":["#7e8cff","#30265e"],"Trance":["#64c5ff","#5c3d9b"],"R&B":["#d49cff","#673b83"],"Soul":["#d6a36d","#68404e"],"Jazz":["#72b8d6","#344c83"],"Blues":["#5489b8","#283c63"],"Lo-fi":["#a68cc9","#4b3c69"],"Indie":["#8dd6bd","#514e9c"],"Akustik":["#a8d68c","#436c5b"],"Folk":["#b7bd82","#45644f"],"Klasik":["#e4c88d","#69518c"],"Film / Oyun Müzikleri":["#8b9ee8","#3c386d"],"Reggae":["#83bd69","#37634d"],"Latin":["#f39b63","#923f69"],"Afrobeat":["#e4b45e","#74434a"],"Ambient":["#8aa7ef","#394d78"],"Chill":["#7cbbd0","#3d547d"],"Diğer":["#b58cff","#5140a0"],"Rap / Hip-hop":["#ff9b54","#7b315e"],"R&B / Soul":["#d49cff","#673b83"],"Jazz / Blues":["#72b8d6","#344c83"],"Indie / Alternatif":["#8dd6bd","#514e9c"],"Akustik / Folk":["#a8d68c","#436c5b"]};
  const GENRE_SYMBOLS={"Pop":"✦","Türkçe Pop":"♫","Rap":"♬","Hip-Hop":"◈","Trap":"▰","Drill":"◆","Arabesk":"♩","Damar":"❧","Fantezi":"✧","Türk Halk Müziği":"♬","Türk Sanat Müziği":"❖","Anadolu Rock":"♬","Rock":"⚡","Alternatif Rock":"◉","Metal":"✹","Punk":"✕","Elektronik":"⌁","House":"⌂","Techno":"▥","Trance":"✧","R&B":"♡","Soul":"♥","Jazz":"♬","Blues":"♪","Lo-fi":"☾","Indie":"✳","Akustik":"♩","Folk":"❀","Klasik":"♜","Film / Oyun Müzikleri":"✧","Reggae":"☀","Latin":"✺","Afrobeat":"◉","Ambient":"☁","Chill":"☾","Diğer":"♫","Rap / Hip-hop":"♬","R&B / Soul":"♡","Jazz / Blues":"♬","Indie / Alternatif":"✳","Akustik / Folk":"♩"};
  const genreGradient=s=>{const a=GENRE_COLORS[s.genre]||GENRE_COLORS["Diğer"],seed=String(s.id||s.title||"D").split("").reduce((n,x)=>n+x.charCodeAt(0),0);return `background:radial-gradient(circle at ${20+seed%60}% ${20+seed%50}%,#ffffff55,transparent 24%),linear-gradient(${115+seed%90}deg,${a[0]},${a[1]})`;};
  // Kurgusal demo kataloğu: gerçek kullanıcı veya yayınlanmış şarkı değildir.
  const DEMO_AUDIO=['https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3','https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3','https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3'];
  const DEMO_SONGS=[
    {id:'demo-1',title:'Gece Yarısı',artist:'deniz.wav',genre:'Indie',plays:2840,likes_count:328,duration:197,tool:'Suno',audio_url:DEMO_AUDIO[0],is_demo:true},
    {id:'demo-2',title:'Kırık Saatler',artist:'aylin.ses',genre:'Arabesk',plays:2630,likes_count:304,duration:214,tool:'Udio',audio_url:DEMO_AUDIO[1],is_demo:true},
    {id:'demo-3',title:'Sokak Lambaları',artist:'kaan_beats',genre:'Rap',plays:2310,likes_count:286,duration:188,tool:'Suno',audio_url:DEMO_AUDIO[2],is_demo:true},
    {id:'demo-4',title:'Lavanta Rüyası',artist:'ilke_loop',genre:'Lo-fi',plays:2160,likes_count:291,duration:183,tool:'Udio',audio_url:DEMO_AUDIO[0],is_demo:true},
    {id:'demo-5',title:'Son Bir Dans',artist:'ece.mp3',genre:'Türkçe Pop',plays:1980,likes_count:260,duration:204,tool:'Suno',audio_url:DEMO_AUDIO[1],is_demo:true},
    {id:'demo-6',title:'Kül ve Ateş',artist:'mert.ai',genre:'Damar',plays:1780,likes_count:246,duration:211,tool:'Suno',audio_url:DEMO_AUDIO[2],is_demo:true},
    {id:'demo-7',title:'Boğazda Akşam',artist:'sude.wav',genre:'Jazz',plays:1620,likes_count:221,duration:205,tool:'Udio',audio_url:DEMO_AUDIO[0],is_demo:true},
    {id:'demo-8',title:'Yol Uzun',artist:'baran.music',genre:'Anadolu Rock',plays:1490,likes_count:203,duration:223,tool:'Suno',audio_url:DEMO_AUDIO[1],is_demo:true},
    {id:'demo-9',title:'Neon Kalp',artist:'mert.ai',genre:'Elektronik',plays:1380,likes_count:192,duration:211,tool:'Udio',audio_url:DEMO_AUDIO[2],is_demo:true},
    {id:'demo-10',title:'Bir Şans Daha',artist:'aylin.ses',genre:'Fantezi',plays:1320,likes_count:184,duration:218,tool:'Suno',audio_url:DEMO_AUDIO[0],is_demo:true},
    {id:'demo-11',title:'Gece Vardiyası',artist:'kaan_beats',genre:'Drill',plays:1180,likes_count:166,duration:225,tool:'Suno',audio_url:DEMO_AUDIO[1],is_demo:true},
    {id:'demo-12',title:'Yağmurdan Sonra',artist:'sude.wav',genre:'Akustik',plays:980,likes_count:152,duration:190,tool:'Udio',audio_url:DEMO_AUDIO[2],is_demo:true},
    {id:'demo-13',title:'Karanlıkta Dans',artist:'baran.music',genre:'Trap',plays:860,likes_count:130,duration:225,tool:'Suno',audio_url:DEMO_AUDIO[0],is_demo:true},
    {id:'demo-14',title:'Gönül Defteri',artist:'ece.mp3',genre:'Türk Sanat Müziği',plays:740,likes_count:118,duration:232,tool:'Udio',audio_url:DEMO_AUDIO[1],is_demo:true}
  ];
  const DEMO_USERS=[
    {username:'deniz.wav',bio:'Gece sürüşleri için indie ve alternatif sesler.',followers:1280,is_demo:true},
    {username:'aylin.ses',bio:'Arabesk, damar ve biraz nostalji.',followers:1140,is_demo:true},
    {username:'kaan_beats',bio:'Rap, drill ve beat denemeleri.',followers:940,is_demo:true},
    {username:'ilke_loop',bio:'Yağmurlu günlerin lo-fi’si.',followers:820,is_demo:true},
    {username:'ece.mp3',bio:'İstanbul, yağmur, Türkçe pop.',followers:760,is_demo:true},
    {username:'mert.ai',bio:'Sentez, elektronik ve yeni sesler.',followers:690,is_demo:true},
    {username:'sude.wav',bio:'Jazz ve akustik kayıtlar.',followers:540,is_demo:true},
    {username:'baran.music',bio:'Anadolu rock ve alternatif.',followers:430,is_demo:true}
  ];
  let sb = null;
  try { if (window.supabase?.createClient) sb = window.supabase.createClient(SUPABASE_URL,SUPABASE_ANON_KEY); } catch(err) { console.warn('Supabase başlatılamadı',err); }
  let currentUser = null, profile = null, songs = [], users = [...DEMO_USERS], currentSong = null, playing = false, currentView = 'home', activeProfile = null, chatTarget = null, playRequestId = 0;
  let liked = new Set(), following = new Set(), disliked = new Set(), localMessages = {}, localPosts = [], localSongs = [], searchTerm = '', selectedGenre = '', messageTab = 'chats', reelIndex = 0, reelStartedAt = 0, reelDuration = 30, reelTimer = null, localRequests = [], localGlobalMessages = [], toastTimer = null, boostTarget = {type:'profile',id:''}, messageChannel = null, followers = new Set();
  let reelList=[],reelObserver=null,reelMuted=true,tapTimer=null;
  const reelVideos=()=>songs.filter(s=>safeUrl(s.video_url)).sort((a,b)=>Number(disliked.has(String(a.id)))-Number(disliked.has(String(b.id))));
  const audio = $('#audio');
  const storage = {get(k,fallback){try{return JSON.parse(localStorage.getItem('doredor:'+k)) ?? fallback}catch{return fallback}},set(k,v){try{localStorage.setItem('doredor:'+k,JSON.stringify(v))}catch{}}};
  const preferences=storage.get('preferences',{autoplay:false,notifications:true,reduceMotion:false,dataSaver:false});
  let recentPlayed=storage.get('recentPlayed',[]), listeningHistory=[], activeLibrary='', libraryRouteActive=false;let repeatMode=storage.get('repeatMode',0),shuffleEnabled=storage.get('shuffleEnabled',false),playOrder=[],queuedSongIds=[],isSeeking=false,queueTab='next';
  liked = new Set(storage.get('likes',[])); following = new Set(storage.get('follows',[])); disliked = new Set(storage.get('dislikes',[])); localMessages = storage.get('messages',{}); localPosts = storage.get('posts',[]); localSongs = storage.get('localSongs',[]); localRequests=storage.get('messageRequests',[]);localGlobalMessages=storage.get('globalMessages',[]);
  const fmt = n => Intl.NumberFormat('tr-TR',{notation:n>=10000?'compact':'standard',maximumFractionDigits:1}).format(Number(n)||0);
  const initials = name => (String(name||'D').trim()[0]||'D').toUpperCase();
  // Kategoriye özel, tamamen yerel SVG kapak üretimi. Aynı şarkı ID'si daima aynı varyasyonu seçer.
  function getDefaultCover(song={}){
    const genre=String(song.genre||'').trim();
    const palette=GENRE_COLORS[genre]||GENRE_COLORS['Diğer'];
    const key=String(song.id??song.title??'doredor');
    let hash=2166136261;
    for(let i=0;i<key.length;i++){hash^=key.charCodeAt(i);hash=Math.imul(hash,16777619);}
    const variant=(hash>>>0)%4;
    const [c1,c2]=palette;
    const motifs=[
      '<circle cx="180" cy="190" r="145" fill="#fff" opacity=".13"/><circle cx="180" cy="190" r="94" fill="none" stroke="#fff" stroke-width="3" opacity=".55"/><path d="M-30 410 C80 270 160 540 300 390 S500 270 650 420" fill="none" stroke="#fff" stroke-width="12" stroke-linecap="round" opacity=".62"/><path d="M-30 465 C90 335 190 590 330 445 S520 340 650 480" fill="none" stroke="#fff" stroke-width="4" opacity=".34"/>',
      '<g fill="#fff" opacity=".68"><rect x="92" y="300" width="24" height="150" rx="12"/><rect x="142" y="235" width="24" height="215" rx="12"/><rect x="192" y="165" width="24" height="285" rx="12"/><rect x="242" y="220" width="24" height="230" rx="12"/><rect x="292" y="270" width="24" height="180" rx="12"/><rect x="342" y="195" width="24" height="255" rx="12"/><rect x="392" y="250" width="24" height="200" rx="12"/><rect x="442" y="315" width="24" height="135" rx="12"/></g><circle cx="430" cy="145" r="95" fill="#fff" opacity=".16"/>',
      '<circle cx="300" cy="270" r="205" fill="none" stroke="#fff" stroke-width="3" opacity=".28"/><circle cx="300" cy="270" r="155" fill="none" stroke="#fff" stroke-width="16" stroke-dasharray="180 55" opacity=".62"/><circle cx="300" cy="270" r="92" fill="#fff" opacity=".15"/><path d="M40 500 L560 80 M110 570 L610 170" stroke="#fff" stroke-width="7" opacity=".35"/>',
      '<path d="M-40 220 C90 70 180 370 300 220 S500 70 650 220" fill="none" stroke="#fff" stroke-width="26" opacity=".5"/><path d="M-40 310 C90 160 180 460 300 310 S500 160 650 310" fill="none" stroke="#fff" stroke-width="13" opacity=".34"/><path d="M-40 400 C90 250 180 550 300 400 S500 250 650 400" fill="none" stroke="#fff" stroke-width="5" opacity=".65"/><circle cx="470" cy="125" r="72" fill="#fff" opacity=".16"/>'
    ];
    const svg=`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 600"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop stop-color="${c1}"/><stop offset="1" stop-color="${c2}"/></linearGradient><radialGradient id="glow"><stop stop-color="#fff" stop-opacity=".34"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient></defs><rect width="600" height="600" fill="url(#g)"/><circle cx="300" cy="270" r="285" fill="url(#glow)"/>${motifs[variant]}<path d="M0 520 Q150 455 300 520 T600 520 V600 H0Z" fill="#100d19" opacity=".22"/><text x="300" y="565" text-anchor="middle" fill="#fff" opacity=".82" font-family="Arial,sans-serif" font-size="20" font-weight="700" letter-spacing="7">DOREDOR</text></svg>`;
    return 'data:image/svg+xml;charset=UTF-8,'+encodeURIComponent(svg);
  }
  const coverHTML=(song,cls='cover')=>{
    const url=safeUrl(song.cover_url||song.cover);
    const fallback=getDefaultCover(song);
    const coverId=song.id?'data-play="'+esc(song.id)+'" role="button" tabindex="0" aria-label="Çal: '+esc(song.title)+'"':'';
    return `<div class="${cls}" ${coverId} style="${url?'':genreGradient(song)}"><img src="${esc(url||fallback)}" data-default-cover="${esc(fallback)}" onerror="this.onerror=null;this.src=this.dataset.defaultCover" alt="${esc(song.title||'Şarkı kapağı')}" width="600" height="600" loading="lazy" decoding="async"><small class="cover-genre">${esc(song.genre||'Doredor')}</small></div>`;
  };
  const userAvatar = (user,cls='avatar') => { const url=safeUrl(user?.avatar_url||user?.avatar); return `<div class="${cls}">${url?`<img src="${esc(url)}" alt="">`:esc(initials(user?.username||user?.artist))}</div>`; };
  function notify(message){const el=$('#toast');el.textContent=message;el.classList.add('show');clearTimeout(toastTimer);toastTimer=setTimeout(()=>el.classList.remove('show'),2600)}
  function setActiveNav(){if(currentView!=='reels')reelObserver?.disconnect();document.body.classList.toggle('reels-mode',currentView==='reels');document.body.classList.toggle('library-mode',currentView==='library');$$('.nav-btn').forEach(b=>b.classList.toggle('active',b.dataset.action===currentView || (currentView==='profile'&&b.dataset.action==='profile')));}
  function songRow(song,index=0){const isLiked=liked.has(String(song.id));return `<article class="song-row ${currentSong?.id===song.id?'active':''}"><span class="rank">${index?String(index).padStart(2,'0'):ico('music',15)}</span>${coverHTML(song)}<div class="song-meta"><div class="song-title">${esc(song.title)} ${song.is_demo?'<span class="tag">Demo</span>':''} ${song.is_sponsored?'<span class="tag">Sponsorlu</span>':''}</div><div class="song-by"><button class="text-btn" data-user="${esc(users.find(u=>String(u.id)===String(song.user_id))?.username||song.artist||'Doredor üyesi')}">${esc(song.artist||'Doredor üyesi')}</button> · ${esc(song.tool||'AI music')} ${currentUser&&String(song.user_id||'')===String(currentUser.id)?`· <button class="text-btn" data-boost-song="${esc(song.id)}">Boost</button>`:''}</div></div><div class="song-stats"><span>${ico('chart',13)} ${fmt(song.plays||0)}</span><span>${ico('heart',13)} ${fmt(song.likes_count||0)}</span></div><button class="play-btn" data-play="${esc(song.id)}" aria-label="Çal">${ico(currentSong?.id===song.id&&playing?'pause':'play',17)}</button><button class="like-btn ${isLiked?'liked':''}" data-like="${esc(song.id)}" aria-label="Beğen">${ico('heart',18)}</button></article>`;}
  function songCard(song){return `<article class="song-card"><div class="card-cover">${coverHTML(song)}<button class="card-play" data-play="${esc(song.id)}" aria-label="Çal">${ico('play',17)}</button></div><div class="card-title">${esc(song.title)}</div><div class="card-by">${esc(song.artist||'Doredor üyesi')} · ${fmt(song.plays||0)} dinleme</div></article>`;}
  function section(title,subtitle,content,action=''){return `<section class="section"><div class="section-head"><div><h2 class="section-title"><span class="spark">✳</span>${title}</h2>${subtitle?`<div class="section-sub">${subtitle}</div>`:''}</div>${action?`<button class="text-btn" data-action="${action}">Tümünü gör ${ico('arrow',14)}</button>`:''}</div>${content}</section>`;}
  function emptyState(title,desc,button=''){return `<div class="empty"><strong>${title}</strong>${desc}${button?`<div style="margin-top:14px"><button class="btn btn-primary" data-action="upload">${ico('plus',16)} Şarkı yükle</button></div>`:''}</div>`;}
  function reelCurrent(){return reelList[reelIndex]||null;}
  function changeReel(dir){
    const feed=$('#reelsFeed');
    if(!feed)return;
    const next=Math.max(0,Math.min(reelList.length-1,reelIndex+Number(dir||0)));
    const card=$('.rd-reel-card[data-i="'+next+'"]',feed);
    if(card)feed.scrollTo({top:card.offsetTop,behavior:'smooth'});
  }
  function playReel(){
    const card=$('.rd-reel-card[data-i="'+reelIndex+'"]');
    const video=card?.querySelector('video');
    if(!video)return;
    if(video.paused){video.play().then(()=>card.classList.remove('is-paused')).catch(()=>notify('Video oynatılamadı.')); }
    else{video.pause();card.classList.add('is-paused');}
  }
  function reelItem(s,i){
    const id=esc(s.id),poster=safeUrl(s.cover_url||s.cover);
    return `<article class="rd-reel-card" data-reel="${id}" data-i="${i}">
      <video class="rd-reel-video" src="${esc(safeUrl(s.video_url))}" ${poster?`poster="${esc(poster)}"`:''} loop muted playsinline webkit-playsinline preload="${i<2&&!preferences.dataSaver?'auto':'metadata'}"></video>
      <div class="rd-reel-shade" aria-hidden="true"></div>
      <div class="rd-reel-center-heart" aria-hidden="true">♥</div>
      <div class="rd-reel-caption">
        <div class="rd-reel-artist">@${esc(s.artist||'doredor')}</div>
        <h2>${esc(s.title||'İsimsiz parça')}</h2>
        <p>${esc(s.genre||'Diğer')} <span>·</span> ${esc(s.tool||'AI music')}</p>
      </div>
      <div class="rd-reel-actions">
        <button class="rd-reel-action ${liked.has(String(s.id))?'is-liked':''}" data-rlike="${id}" aria-label="Beğen"><span class="rd-reel-action-icon">♥</span><span class="rd-reel-count">${fmt(s.likes_count||0)}</span></button>
        <button class="rd-reel-action" data-rskip="${id}" aria-label="Bu içeriği daha az göster"><span class="rd-reel-action-icon">⌄</span><span class="rd-reel-action-label">Geç</span></button>
      </div>
      <div class="rd-reel-progress"><span></span></div>
    </article>`;
  }
  async function reelLike(id,card,double){
    const key=String(id);
    if(!(double&&liked.has(key)))await toggleLike(id);
    const on=liked.has(key),song=songs.find(s=>String(s.id)===key);
    const btn=card?.querySelector('[data-rlike]');
    if(btn){btn.classList.toggle('is-liked',on);const count=btn.querySelector('.rd-reel-count');if(count)count.textContent=fmt(song?.likes_count||0);}
    if(double||on){const heart=card?.querySelector('.rd-reel-center-heart');if(heart){heart.classList.remove('is-pop');void heart.offsetWidth;heart.classList.add('is-pop');}}
  }
  function setupReelObserver(feed){
    reelObserver?.disconnect();
    reelObserver=new IntersectionObserver(entries=>{
      entries.forEach(entry=>{
        const card=entry.target,video=card.querySelector('video');
        if(!video)return;
        if(entry.isIntersecting&&entry.intersectionRatio>=.65){
          reelIndex=Number(card.dataset.i)||0;
          $$('.rd-reel-card',feed).forEach(other=>{if(other!==card){const v=other.querySelector('video');v?.pause();}});
          video.muted=reelMuted;
          const promise=video.play();
          if(promise?.catch)promise.catch(()=>{
            video.muted=true;reelMuted=true;
            const mute=$('#rdReelMute');if(mute)mute.textContent='🔇';
            video.play().catch(()=>card.classList.add('is-paused'));
          });
          card.classList.remove('is-paused');
        }else{
          video.pause();
          card.classList.remove('is-paused');
        }
      });
    },{root:feed,threshold:[0,.35,.65,.85]});
    $$('.rd-reel-card',feed).forEach(card=>reelObserver.observe(card));
  }
  function renderReels(){
    currentView='reels';setActiveNav();
    audio.pause();playing=false;updatePlayer();
    $('#sidebar').innerHTML='';
    reelList=reelVideos();
    reelObserver?.disconnect();
    if(!reelList.length){
      $('#main').innerHTML=`<section class="rd-reels-screen rd-reels-empty">
        <header class="rd-reels-header"><button class="rd-reel-top-button" data-action="home" aria-label="Kapat">×</button><strong>DOREDOR <span>REELS</span></strong><span class="rd-reel-header-spacer"></span></header>
        <div class="rd-reel-empty-content"><div class="rd-reel-empty-icon">▶</div><h1>Henüz video yok</h1><p>Reels akışında yalnızca video klip eklenmiş şarkılar görünür.</p><button class="rd-reel-upload" data-action="upload">Video klipli şarkı yükle</button></div>
      </section>`;
      return;
    }
    reelIndex=Math.max(0,Math.min(reelIndex,reelList.length-1));
    $('#main').innerHTML=`<section class="rd-reels-screen">
      <header class="rd-reels-header">
        <button class="rd-reel-top-button" data-action="home" aria-label="Reels ekranını kapat">×</button>
        <strong>DOREDOR <span>REELS</span></strong>
        <button class="rd-reel-top-button" id="rdReelMute" aria-label="Sesi aç veya kapat">${reelMuted?'🔇':'🔊'}</button>
      </header>
      <div class="rd-reels-feed" id="reelsFeed">${reelList.map(reelItem).join('')}</div>
    </section>`;
    const feed=$('#reelsFeed');
    const active=$('.rd-reel-card[data-i="'+reelIndex+'"]',feed);
    if(active)feed.scrollTop=active.offsetTop;
    setupReelObserver(feed);
    $('#rdReelMute').addEventListener('click',()=>{
      reelMuted=!reelMuted;
      $('#rdReelMute').textContent=reelMuted?'🔇':'🔊';
      const card=$('.rd-reel-card[data-i="'+reelIndex+'"]',feed),video=card?.querySelector('video');
      if(video){video.muted=reelMuted;if(!video.paused)video.play().catch(()=>{});}
    });
    feed.addEventListener('timeupdate',event=>{
      const video=event.target;
      if(!(video instanceof HTMLVideoElement)||!video.duration)return;
      const bar=video.closest('.rd-reel-card')?.querySelector('.rd-reel-progress span');
      if(bar)bar.style.width=(video.currentTime/video.duration*100)+'%';
    },true);
    feed.addEventListener('click',async event=>{
      const card=event.target.closest('.rd-reel-card');if(!card)return;
      const like=event.target.closest('[data-rlike]');
      if(like){event.preventDefault();event.stopPropagation();await reelLike(like.dataset.rlike,card,false);return;}
      const skip=event.target.closest('[data-rskip]');
      if(skip){event.preventDefault();event.stopPropagation();await setSongFeedback(skip.dataset.rskip,'dislike');changeReel(1);return;}
      if(event.target.closest('button'))return;
      if(tapTimer){clearTimeout(tapTimer);tapTimer=null;await reelLike(card.dataset.reel,card,true);return;}
      tapTimer=setTimeout(()=>{tapTimer=null;if(card.dataset.i===String(reelIndex))playReel();},260);
    });
    feed.addEventListener('scroll',()=>{const index=Math.round(feed.scrollTop/Math.max(1,feed.clientHeight));if(Number.isFinite(index))reelIndex=Math.max(0,Math.min(index,reelList.length-1));},{passive:true});
  }
  function homeTabIcon(icon){
    const value=String(icon||'');
    if(/^<svg[\s\S]*<\/svg>$/i.test(value))return value;
    const url=safeUrl(value);
    return url?'<img src="'+esc(url)+'" alt="">':ico('music',34);
  }
  function renderHome(){
    currentView='home';setActiveNav();
    const feed=[...songs].sort((a,b)=>Number(!!b.is_sponsored)-Number(!!a.is_sponsored)||Number(disliked.has(String(a.id)))-Number(disliked.has(String(b.id)))||new Date(b.created_at||0)-new Date(a.created_at||0));
    const tiles=GENRES.map(g=>{const a=GENRE_COLORS[g];return `<button class="genre-chip ${selectedGenre===g?'active':''}" style="--genre-bg:linear-gradient(130deg,${a[0]},${a[1]})" data-genre="${esc(g)}"><b><i aria-hidden="true">${GENRE_SYMBOLS[g]||"♫"}</i> ${esc(g)}</b><span>${songs.filter(s=>s.genre===g).length} parça</span></button>`;}).join('');
    const homeTabs=HOME_TABS.map(tab=>`<button class="home-library-card" style="--home-tab-gradient:${tab.gradient}" data-library="${esc(tab.id)}" aria-label="${esc(tab.title)}"><span class="home-library-icon">${homeTabIcon(tab.icon)}</span><span class="home-library-title">${esc(tab.title)}</span></button>`).join('');
    const visible=selectedGenre?feed.filter(s=>s.genre===selectedGenre):feed;
    const content=`<section class="section"><div class="section-head"><div><h2 class="section-title">${esc(selectedGenre||'Müzik akışı')}</h2><div class="section-sub">${selectedGenre?'Bu tarzdaki topluluk paylaşımları':'Topluluğun en yeni paylaşımları'}</div></div></div>${visible.length?`<div class="song-list">${visible.map((s,i)=>songRow(s,i+1)).join('')}</div>`:emptyState('Bu türde henüz parça yok','İlk şarkıyı sen paylaş.',true)}</section>`;
    $('#main').innerHTML=`<div class="page-enter"><section class="section home-library-section"><div class="home-library-grid">${homeTabs}</div></section><section class="section"><div class="section-head"><div><h2 class="section-title">Tarzını seç</h2><div class="section-sub">Bir kategoriye dokun, kendi akışını oluştur.</div></div></div><div class="genre-strip"><button class="genre-chip ${!selectedGenre?'active':''}" style="--genre-bg:linear-gradient(130deg,#5c4b83,#302746)" data-genre=""><b>Tümü</b><span>${songs.length} parça</span></button>${tiles}</div></section>${content}</div>`;
    renderSidebar();
  }
  async function fetchMissingLibrarySongs(ids){
    const missing=[...new Set(ids.map(String))].filter(id=>!id.startsWith('demo-')&&!songs.some(s=>String(s.id)===id));
    if(!sb||!missing.length)return;
    try{const {data,error}=await sb.from('songs').select('*').in('id',missing);if(error)throw error;songs.push(...(data||[]).map(s=>({...s,artist:s.artist||users.find(u=>String(u.id)===String(s.user_id))?.username||'Doredor üyesi'})));}
    catch(err){console.warn('Kütüphane şarkıları yüklenemedi:',err);}
  }
  async function loadListeningHistory(){
    if(!currentUser||!sb)return;
    try{
      const {data,error}=await sb.from('listening_history').select('song_id,played_at').eq('user_id',currentUser.id).order('played_at',{ascending:false}).limit(50);
      if(error)throw error;
      const remote=data||[];
      const local=recentPlayed.map(id=>({song_id:String(id),played_at:null}));
      const merged=[...remote,...local].filter((row,index,all)=>all.findIndex(x=>String(x.song_id)===String(row.song_id))===index).slice(0,50);
      listeningHistory=merged;
      recentPlayed=merged.map(x=>String(x.song_id));
      storage.set('recentPlayed',recentPlayed);
      await fetchMissingLibrarySongs(recentPlayed);
    }catch(err){
      listeningHistory=recentPlayed.map(id=>({song_id:String(id),played_at:null}));
      console.warn('Sunucu dinleme geçmişi alınamadı; yerel geçmiş kullanılacak:',err);
    }
  }
  async function recordSongPlay(song){
    if(!song)return;
    const id=String(song.id),playedAt=new Date().toISOString();
    recentPlayed=[id,...recentPlayed.filter(x=>String(x)!==id)].slice(0,50);
    storage.set('recentPlayed',recentPlayed);
    listeningHistory=[{song_id:id,played_at:playedAt},...listeningHistory.filter(x=>String(x.song_id)!==id)].slice(0,50);
    if(sb&&currentUser){
      const {error}=await sb.from('listening_history').upsert({user_id:currentUser.id,song_id:id,played_at:playedAt},{onConflict:'user_id,song_id'});
      if(error)console.warn('Dinleme geçmişi sunucuya kaydedilemedi. listening_history SQL migration çalıştırılmalı:',error);
    }
  }
  async function openLibrary(id){
    if(!HOME_TABS.some(x=>x.id===id))return;
    activeLibrary=id;
    if(!libraryRouteActive){history.pushState({doredorLibrary:true},'',location.pathname+location.search+'#'+id);libraryRouteActive=true;}
    await renderLibrary();
  }
  async function renderLibrary(){
    currentView='library';setActiveNav();
    const tab=HOME_TABS.find(x=>x.id===activeLibrary)||HOME_TABS[0];
    if(!currentUser){
      $('#main').innerHTML=`<div class="page-enter library-page"><header class="library-page-head"><button class="library-back" data-library-back aria-label="Ana sayfaya dön">←</button><h1>${esc(tab.title)}</h1></header><div class="library-login"><div class="library-login-icon">${homeTabIcon(tab.icon)}</div><h2>Giriş yap</h2><p>Bu listeyi görmek için hesabına giriş yapmalısın.</p><button class="btn btn-primary" data-action="loginLibrary">Giriş yap</button></div></div>`;
      return;
    }
    if(activeLibrary==='history'&&sb&&listeningHistory.length===0)await loadListeningHistory();
    const ids=activeLibrary==='history'?listeningHistory.map(x=>String(x.song_id)):[...liked];
    await fetchMissingLibrarySongs(ids);
    const list=activeLibrary==='history'
      ? listeningHistory.map(x=>songs.find(s=>String(s.id)===String(x.song_id))).filter(Boolean).slice(0,50)
      : ids.map(id=>songs.find(s=>String(s.id)===String(id))).filter(Boolean);
    const emptyTitle=activeLibrary==='history'?'Henüz dinlediğin şarkı yok':'Henüz beğendiğin şarkı yok';
    $('#main').innerHTML=`<div class="page-enter library-page"><header class="library-page-head"><button class="library-back" data-library-back aria-label="Ana sayfaya dön">←</button><div><h1>${esc(tab.title)}</h1><p>${activeLibrary==='history'?'En son dinlediklerin':'Beğendiğin tüm parçalar'}</p></div><span class="library-count">${list.length}</span></header>${list.length?`<div class="song-list library-song-list">${list.map((song,i)=>songRow(song,i+1)).join('')}</div>`:`<div class="library-empty"><div class="library-empty-icon">${homeTabIcon(tab.icon)}</div><strong>${emptyTitle}</strong></div>`}</div>`;
  }
  function renderSidebar(){$('#sidebar').innerHTML=`<section class="side-card"><div class="side-head">Öne çıkan üreticiler <span class="tag">Örnek hesaplar</span></div>${users.filter(u=>u.is_demo).slice(0,6).map(u=>`<div class="side-item">${userAvatar(u)}<div class="side-user"><b>${esc(u.username)}</b><span>${fmt(u.followers||0)} takipçi</span></div><button class="follow-mini" data-user="${esc(u.username)}">Profili gör</button></div>`).join('')}</section><section class="side-card"><div class="side-head">Telif notu</div><p style="font-size:12px;color:var(--muted);margin:0">Yalnızca paylaşma hakkına sahip olduğun sesleri yükle. Üretim aracının lisans ve kullanım koşullarını kontrol etmeyi unutma.</p></section>`;}
  function renderDiscover(){currentView='discover';setActiveNav();const q=searchTerm.toLowerCase();const filtered=songs.filter(s=>`${s.title} ${s.artist} ${s.tool} ${s.genre||''}`.toLowerCase().includes(q)&&(!selectedGenre||s.genre===selectedGenre)).sort((a,b)=>Number(!!b.is_sponsored)-Number(!!a.is_sponsored)||Number(disliked.has(String(a.id)))-Number(disliked.has(String(b.id))));$('#main').innerHTML=`<div class="page-enter"><section class="section"><h2 class="section-title">Keşfet</h2><div class="section-sub">Yeni favorini bul.</div><div class="field" style="margin:0 0 14px"><input id="discoverSearch" type="search" placeholder="Şarkı, üretici veya tarz ara..." value="${esc(searchTerm)}"></div><div class="genre-strip"><button class="genre-chip ${!selectedGenre?'active':''}" style="--genre-bg:linear-gradient(130deg,#5c4b83,#302746)" data-genre=""><b>Tümü</b></button>${GENRES.map(g=>{const a=GENRE_COLORS[g];return `<button class="genre-chip ${selectedGenre===g?'active':''}" style="--genre-bg:linear-gradient(130deg,${a[0]},${a[1]})" data-genre="${esc(g)}"><b>${esc(g)}</b></button>`;}).join('')}</div>${filtered.length?`<div class="song-list">${filtered.map((s,i)=>songRow(s,i+1)).join('')}</div>`:emptyState('Sonuç bulunamadı','Başka bir kelimeyle veya türle tekrar dene.')}</section></div>`;renderSidebar();}
  async function renderProfile(userName){currentView='profile';activeProfile=userName||profile?.username||'sen';setActiveNav();const own=activeProfile===(profile?.username||'sen');const user=users.find(u=>u.username===activeProfile)||{username:activeProfile,bio:own?profile?.bio||'':'',avatar_url:own?profile?.avatar_url:''};const ownSongs=songs.filter(s=>own?String(s.user_id||'')===String(currentUser?.id||''):(s.artist===activeProfile));let posts=localPosts.filter(p=>p.username===activeProfile);if(sb&&user.id){try{const {data,error}=await sb.from('profile_posts').select('*').eq('user_id',user.id).order('created_at',{ascending:false}).limit(30);if(error)throw error;posts=data||[];}catch(err){console.warn('Profil gönderileri yüklenemedi:',err);}}const postMarkup=posts.length?posts.map(p=>`<article class="side-card" style="margin:10px 0"><div class="section-sub">${new Date(p.created_at||Date.now()).toLocaleDateString('tr-TR')}</div><p style="white-space:pre-wrap;margin:8px 0 0">${esc(p.content||p.text||'')}</p></article>`).join(''):emptyState('Henüz gönderi yok','Bu profilde henüz bir paylaşım bulunmuyor.');$('#main').innerHTML=`<div class="page-enter"><div class="profile-head">${userAvatar(user)}<div class="profile-details"><h2>${esc(user.username)}</h2><p>${esc(user.bio||'Henüz biyografi eklenmemiş.')}</p><div class="profile-stats"><span><b>${ownSongs.length}</b> şarkı</span><span><b>${fmt(user.followers||0)}</b> takipçi</span></div></div></div><div class="hero-actions" style="margin:0 0 20px">${own?`<button class="btn btn-soft" data-action="editProfile">${ico('settings',16)} Profili düzenle</button><button class="btn btn-soft" data-action="boost-profile">${ico('spark',16)} Profili öne çıkar</button>`:`<button class="btn btn-primary" data-follow="${esc(user.username)}">${following.has(user.username)?'Takiptesin':'Takip et'}</button><button class="btn btn-soft" data-message="${esc(user.username)}">${ico('message',16)} Mesaj gönder</button>`}</div>${own?`<form id="postForm" class="side-card" style="margin-bottom:20px"><div class="side-head">Toplulukla paylaş</div><textarea id="postContent" maxlength="1000" rows="3" placeholder="Aklından geçenleri yaz..." required></textarea><button class="btn btn-primary" type="submit" style="margin-top:10px">Gönderiyi paylaş</button><div class="form-error" id="postError"></div></form>`:''}${section('Gönderiler','Profil paylaşımları',postMarkup)}${section('Şarkıları','Bu üreticinin paylaştığı parçalar',ownSongs.length?`<div class="song-list">${ownSongs.map(songRow).join('')}</div>`:emptyState('Henüz şarkı yok','Bu profilde henüz şarkı bulunmuyor.',own))}</div>`;renderSidebar();}async function renderMessages(){currentView='messages';setActiveNav();let rows=[];if(sb&&currentUser){try{const {data,error}=await sb.from('messages').select('*').order('created_at',{ascending:true}).limit(200);if(error)throw error;rows=data||[];}catch(err){console.warn('Mesajlar yüklenemedi:',err);notify('Mesaj tabloları hazır değil; yerel önizleme gösteriliyor.');}}const username=id=>users.find(u=>String(u.id)===String(id))?.username||'Kullanıcı';const incoming=rows.filter(m=>m.room==='direct'&&m.recipient_id===currentUser?.id&&m.status==='pending');const accepted=rows.filter(m=>m.room==='direct'&&m.status==='accepted');const chats={};accepted.forEach(m=>{const other=m.sender_id===currentUser?.id?m.recipient_id:m.sender_id;if(other){const n=username(other);chats[n]=m;}});const globals=rows.filter(m=>m.room==='global');const tabs=`<div class="message-tabs"><button data-msg-tab="chats" class="${messageTab==='chats'?'active':''}">Sohbetler</button><button data-msg-tab="requests" class="${messageTab==='requests'?'active':''}">İstekler ${incoming.length?(`(${incoming.length})`):''}</button><button data-msg-tab="global" class="${messageTab==='global'?'active':''}">Global</button></div>`;let body='';if(messageTab==='chats'){const names=Object.keys(chats);body=names.length?`<div class="chat-list">${names.map(name=>{const last=chats[name];return `<button class="chat-item" data-chat="${esc(name)}">${userAvatar({username:name})}<div class="chat-copy"><b>${esc(name)}</b><span>${esc(last.body||'Sohbeti aç')}</span></div>${ico('arrow',16)}</button>`}).join('')}</div>`:emptyState('Henüz sohbetin yok','Bir üreticinin profiline gidip sohbet başlatabilirsin.');}if(messageTab==='requests'){body=incoming.length?incoming.map(x=>`<div class="chat-item">${userAvatar({username:username(x.sender_id)})}<div class="chat-copy"><b>${esc(username(x.sender_id))}</b><span>${esc(x.body)}</span></div><button class="btn btn-primary" data-accept-request="${esc(x.id)}">Kabul et</button></div>`).join(''):emptyState('Mesaj isteği yok','Takip etmediğin kişilerden gelen mesajlar burada görünür.');}if(messageTab==='global'){body=`<div class="message-notice">Tek ortak oda · Katılım herkese açık.</div><div class="bubble-list" style="min-height:180px;max-height:45vh;overflow:auto">${globals.map(m=>`<div class="bubble ${m.sender_id===currentUser?.id?'mine':''}"><b>${esc(username(m.sender_id))}</b><br>${esc(m.body)}</div>`).join('')||'<div class="empty">Ortak odada henüz mesaj yok.</div>'}</div><form id="globalChatForm" class="chat-compose"><input id="globalChatInput" maxlength="300" placeholder="Global odaya yaz..." autocomplete="off" required><button class="btn btn-primary">Gönder</button></form>`;}$('#main').innerHTML=`<section class="section"><h2 class="section-title">Mesajlar</h2><div class="section-sub">Sohbetlerin, mesaj isteklerin ve ortak oda.</div>${tabs}${body}</section>`;renderSidebar();if(messageTab==='global'){const box=$('.bubble-list');if(box)box.scrollTop=box.scrollHeight;}}
async function renderChat(name){chatTarget=name;currentView='chat';setActiveNav();const target=users.find(u=>u.username===name);let msgs=[];if(sb&&currentUser&&target?.id){try{const {data,error}=await sb.from('messages').select('*').eq('room','direct').eq('status','accepted').or(`and(sender_id.eq.${currentUser.id},recipient_id.eq.${target.id}),and(sender_id.eq.${target.id},recipient_id.eq.${currentUser.id})`).order('created_at',{ascending:true}).limit(200);if(error)throw error;msgs=data||[];}catch(err){console.warn('Sohbet açılamadı:',err);}}else{msgs=localMessages[name]||[];}$('#main').innerHTML=`<section class="section"><div class="section-head"><button class="text-btn" data-action="messages">← Mesajlara dön</button><b>${esc(name)}</b></div><div class="bubble-list" id="bubbleList">${msgs.map(m=>{const mine=m.sender_id?m.sender_id===currentUser?.id:m.from==='me';return `<div class="bubble ${mine?'mine':''}">${esc(m.body||m.text)}</div>`;}).join('')||'<div class="empty">İlk mesajı sen gönder.</div>'}</div><form class="chat-compose" id="chatForm"><input id="chatInput" maxlength="500" placeholder="Mesajını yaz..." autocomplete="off" required><button class="btn btn-primary" type="submit">${ico('arrow',16)}</button></form></section>`;renderSidebar();$('#bubbleList').scrollTop=$('#bubbleList').scrollHeight;}function renderSettings(){currentView='settings';setActiveNav();$('#main').innerHTML=`<section class="section"><h2 class="section-title">Ayarlar</h2><div class="settings-grid" style="display:grid;gap:14px;margin-top:17px"><div class="settings-group"><h3>Hesap</h3><div class="settings-row"><div><b>${esc(profile?.username||currentUser?.email||'Kullanıcı')}</b><span>${esc(currentUser?.email||'Oturum açık')}</span></div><button class="btn btn-soft" data-action="editProfile">Düzenle</button></div><div class="settings-row"><div><b>Profilimi öne çıkar</b><span>Daha fazla müzik dinleyicisine ulaş</span></div><button class="btn btn-soft" data-action="boost-profile">Boost</button></div></div><div class="settings-group"><h3>Oynatma ve görünüm</h3><label class="settings-row"><span><b>Otomatik oynatma</b><span>Reels'te sıradaki parçayı başlat</span></span><input type="checkbox" data-setting="autoplay" ${preferences.autoplay?'checked':''}></label><label class="settings-row"><span><b>Hareketi azalt</b><span>Geçiş animasyonlarını azalt</span></span><input type="checkbox" data-setting="reduceMotion" ${preferences.reduceMotion?'checked':''}></label><label class="settings-row"><span><b>Veri tasarrufu</b><span>Video önizlemelerini sınırlamaya hazır</span></span><input type="checkbox" data-setting="dataSaver" ${preferences.dataSaver?'checked':''}></label></div><div class="settings-group"><h3>Bildirimler</h3><label class="settings-row"><span><b>Uygulama bildirimleri</b><span>Bu cihazdaki bildirim tercihleri</span></span><input type="checkbox" data-setting="notifications" ${preferences.notifications?'checked':''}></label></div><div class="settings-group"><h3>Gizlilik ve güvenlik</h3><p class="hint">Mesaj istekleri, takip ve profil görünürlüğü hesap düzeyinde Supabase politikalarıyla korunacak. Bu ekrandaki yerel tercihler sunucu güvenlik kurallarının yerine geçmez.</p><button class="btn btn-soft" data-action="messages">Mesaj ayarları ve istekler</button></div><div class="settings-group"><h3>Depolama ve hesap</h3><div class="settings-row"><div><b>Yerel tercihler</b><span>Bu cihazdaki uygulama tercihleri</span></div><button class="btn btn-soft" data-action="clearCache">Sıfırla</button></div><div class="settings-row"><div><b>Oturumu kapat</b><span>Bu cihazdaki oturumu kapat</span></div><button class="btn btn-danger" data-action="logout">${ico('logout',15)} Çıkış</button></div></div></div></section>`;renderSidebar();if(preferences.reduceMotion)document.documentElement.classList.add('reduce-motion');else document.documentElement.classList.remove('reduce-motion');}
function renderBoost(){currentView='boost';setActiveNav();const targetName=boostTarget.type==='song'?(songs.find(s=>String(s.id)===String(boostTarget.id))?.title||'Şarkı'):(profile?.username||'Profilim');const plans=[{name:'Günlük',price:'100 TL',duration:'24 saat',detail:'Keşfet ve akışta daha görünür ol.'},{name:'Haftalık',price:'550 TL',duration:'7 gün',detail:'Daha uzun süreli görünürlük.'},{name:'Aylık',price:'1.500 TL',duration:'30 gün',detail:'Profilini veya parçanı düzenli öne çıkar.'}];$('#main').innerHTML=`<section class="section"><button class="text-btn" data-action="profile">← Profile dön</button><h2 class="section-title" style="margin-top:12px">Daha fazla kişiye ulaş</h2><p class="section-sub">${boostTarget.type==='song'?'Şarkı':'Profil'}: <b>${esc(targetName)}</b></p><div class="cards" style="margin-top:18px">${plans.map(p=>`<article class="song-card" style="padding:20px"><div class="eyebrow">${p.duration}</div><h3 style="margin:8px 0;font:700 20px 'Space Grotesk'">${p.name}</h3><div style="font:700 25px 'Space Grotesk';color:var(--lime)">${p.price}</div><p class="section-sub">${p.detail}</p><button class="btn btn-soft" style="width:100%" disabled>Ödeme altyapısı bekleniyor</button></article>`).join('')}</div><div class="message-notice" style="margin-top:18px">Boost paketlerinin fiyatları ve tanımları hazır. Gerçek ödeme, kampanya başlatma ve sponsorlu gösterim için ödeme sağlayıcısı ile sunucu tarafı doğrulaması henüz bağlanmadı; bu nedenle şu an ücret alınmaz.</div><button class="btn btn-soft" data-action="profile">Profile dön</button></section>`;renderSidebar();}function renderUpload(){currentView='upload';setActiveNav();$('#main').innerHTML=`<div class="page-enter"><section class="section"><h2 class="section-title">Yeni şarkı yükle</h2><div class="section-sub">Parçanı doğru türle paylaş, yeni dinleyicilere ulaş.</div><form id="uploadForm" class="side-card" style="margin-top:17px"><div class="field"><label for="songFile">Ses dosyası *</label><input id="songFile" type="file" accept="audio/*" required><span class="hint">MP3, WAV, M4A, AAC, OGG veya FLAC. En fazla 25 MB.</span></div><div class="field"><label for="coverFile">Kapak görseli</label><input id="coverFile" type="file" accept="image/png,image/jpeg,image/webp"><span class="hint">Kapak eklemezsen türüne göre otomatik kapak oluşturulur.</span></div><div class="field"><label for="videoFile">Reels video klibi (isteğe bağlı)</label><input id="videoFile" type="file" accept="video/mp4,video/webm,video/quicktime"><span class="hint">En fazla 50 MB. Video yoksa anonim kapak kullanılır.</span></div><div class="field"><label for="songTitle">Şarkı adı *</label><input id="songTitle" maxlength="80" placeholder="Örn. Gece Yarısı" required></div><div class="field"><label for="songGenre">Müzik türü *</label><select id="songGenre" required><option value="">Tür seç</option>${GENRES.map(g=>`<option value="${esc(g)}">${esc(g)}</option>`).join('')}</select></div><div class="field"><label>Reels kesiti (saniye, isteğe bağlı)</label><div class="row" style="display:flex;gap:10px"><input id="chorusStart" type="number" min="0" step="1" placeholder="Başlangıç"><input id="chorusEnd" type="number" min="1" step="1" placeholder="Bitiş"></div><span class="hint">Belirtilmezse şarkının başından 30 saniye kullanılır.</span></div><div class="field"><label for="songTool">Hangi araçla üretildi?</label><select id="songTool"><option>Suno</option><option>Udio</option><option>Stable Audio</option><option>Diğer</option></select></div><div class="field"><label for="songLyrics">Şarkı sözleri (isteğe bağlı)</label><textarea id="songLyrics" maxlength="6000" placeholder="Şarkı sözlerini buraya ekle..."></textarea></div><label style="display:flex;gap:9px;align-items:flex-start;font-size:12px;color:var(--muted)"><input type="checkbox" id="rightsCheck" required style="margin-top:3px">Bu içeriği paylaşma hakkım olduğunu ve kullandığım aracın koşullarına uyduğumu onaylıyorum.</label><div class="form-error" id="uploadError"></div><button class="btn btn-primary" type="submit">${ico('upload',17)} Şarkıyı paylaş</button></form></section></div>`;renderSidebar();}
  function render(){if(currentView==='home')renderHome();else if(currentView==='library')renderLibrary();else if(currentView==='discover')renderDiscover();else if(currentView==='reels')renderReels();else if(currentView==='profile')renderProfile(activeProfile);else if(currentView==='messages')renderMessages();else if(currentView==='chat')renderChat(chatTarget);else if(currentView==='settings')renderSettings();else if(currentView==='boost')renderBoost();else if(currentView==='upload')renderUpload();}
  const formatTime=v=>{const n=Math.max(0,Math.floor(Number(v)||0));return Math.floor(n/60)+':'+String(n%60).padStart(2,'0');};
  function syncPlayOrder(){const ids=songs.filter(s=>s.audio_url||s.src).map(s=>String(s.id));if(!playOrder.length)playOrder=ids;else{const valid=new Set(ids);playOrder=playOrder.filter(x=>valid.has(x));ids.forEach(x=>{if(!playOrder.includes(x))playOrder.push(x);});}}
  function shuffleArray(a){a=[...a];for(let i=a.length-1;i>0;i--){const j=Math.floor(Math.random()*(i+1));[a[i],a[j]]=[a[j],a[i]];}return a;}
  function setShuffle(on){shuffleEnabled=!!on;syncPlayOrder();const cur=String(currentSong?.id||'');const rest=playOrder.filter(x=>x!==cur);playOrder=shuffleEnabled?[...(cur?[cur]:[]),...shuffleArray(rest)]:songs.filter(s=>s.audio_url||s.src).map(s=>String(s.id));storage.set('shuffleEnabled',shuffleEnabled);updatePlayer();}
  function cycleRepeat(){repeatMode=(repeatMode+1)%3;storage.set('repeatMode',repeatMode);updatePlayer();}
  function seekTo(v){if(audio.readyState<1||!Number.isFinite(audio.duration)||audio.duration<=0)return;const target=Math.max(0,Math.min(audio.duration,Number(v)||0));try{audio.currentTime=target;updatePlayer();updateMediaPosition();}catch(err){console.warn('Şarkıda konum değiştirilemedi:',err);}}
  function skipSeconds(n){if(Number.isFinite(audio.duration))seekTo(audio.currentTime+n);}
  function updateMediaPosition(){try{if('mediaSession'in navigator&&audio.duration>0)navigator.mediaSession.setPositionState({duration:audio.duration,playbackRate:audio.playbackRate,position:Math.min(audio.currentTime,audio.duration)});}catch{}}
  function updateMediaSession(){if(!('mediaSession'in navigator)||!currentSong)return;const cover=safeUrl(currentSong.cover_url||currentSong.cover)||getDefaultCover(currentSong);try{navigator.mediaSession.metadata=new MediaMetadata({title:currentSong.title||'Doredor',artist:currentSong.artist||'Doredor',album:currentSong.genre||'Doredor',artwork:[{src:cover,sizes:'512x512',type:cover.startsWith('data:')?'image/svg+xml':'image/jpeg'}]});}catch{}const h={play:()=>audio.play().catch(()=>{}),pause:()=>audio.pause(),previoustrack:()=>nextSong(-1),nexttrack:()=>nextSong(1),seekto:d=>{if(Number.isFinite(d.seekTime))seekTo(d.seekTime);},seekbackward:d=>skipSeconds(-(d.seekOffset||10)),seekforward:d=>skipSeconds(d.seekOffset||10)};Object.entries(h).forEach(([k,v])=>{try{navigator.mediaSession.setActionHandler(k,v);}catch{}});updateMediaPosition();}
  function queueSong(id){const k=String(id);if(k===String(currentSong?.id)||queuedSongIds.includes(k)){notify('Şarkı zaten sırada.');return;}queuedSongIds.push(k);renderQueueDrawer();notify('Kuyruğa eklendi.');}
  function queueList(){return [...queuedSongIds,...playOrder.filter(x=>x!==String(currentSong?.id)&&!queuedSongIds.includes(x))].map(id=>songs.find(s=>String(s.id)===id)).filter(Boolean);}
  function recommendedSongs(){const excluded=new Set([String(currentSong?.id),...queuedSongIds]);const genre=String(currentSong?.genre||'').toLowerCase();return songs.filter(s=>(s.audio_url||s.src)&&!excluded.has(String(s.id))).sort((a,b)=>(Number(String(b.genre||'').toLowerCase()===genre)-Number(String(a.genre||'').toLowerCase()===genre))||(Number(b.plays||0)+2*Number(b.likes_count||0))-(Number(a.plays||0)+2*Number(a.likes_count||0))).slice(0,20);}
  function queueRow(s,mode){const cover=safeUrl(s.cover_url||s.cover)||getDefaultCover(s);const action=mode===true?'<button class="queue-add" data-qremove="'+esc(s.id)+'" aria-label="Kuyruktan çıkar">'+ico('close',17)+'</button>':mode===false?'<button class="queue-add" data-qadd="'+esc(s.id)+'" aria-label="Kuyruğa ekle">'+ico('plus',17)+'</button>':'';return '<div class="queue-song"><img src="'+esc(cover)+'" alt=""><button class="queue-song-main" data-qplay="'+esc(s.id)+'"><b>'+esc(s.title||'İsimsiz şarkı')+'</b><span>'+esc(s.artist||'Doredor üyesi')+'</span></button>'+action+'</div>';}
  function renderQueueDrawer(){if(!$('#queueDrawer'))return;const q=queueList(),r=recommendedSongs();$('#queueNextList').innerHTML=q.map(s=>queueRow(s,queuedSongIds.includes(String(s.id)))).join('')||'<div class="queue-empty">Sırada başka şarkı yok.</div>';$('#queueRecommendedList').innerHTML=r.map(s=>queueRow(s,false)).join('')||'<div class="queue-empty">Şimdilik öneri bulunamadı.</div>';$('#queueNextList').hidden=queueTab!=='next';$('#queueRecommendedList').hidden=queueTab!=='recommended';$('[data-qtab]').forEach(b=>b.classList.toggle('active',b.dataset.qtab===queueTab));}
  function openQueueDrawer(tab=queueTab){queueTab=tab;renderQueueDrawer();$('#queueDrawer')?.classList.add('open');}
  function closeQueueDrawer(){$('#queueDrawer')?.classList.remove('open');}
  function updateRepeatShuffle(){['repeatBtn','fullRepeat'].forEach(id=>{const b=$('#'+id);if(b){b.classList.toggle('active',repeatMode!==0);b.innerHTML=ico('repeat',19)+(repeatMode===2?'<small class="repeat-one">1</small>':'');}});['shuffleBtn','fullShuffle'].forEach(id=>$('#'+id)?.classList.toggle('active',shuffleEnabled));}
  function updatePlayer(){if(!currentSong||currentView==='reels'){$('#player').classList.remove('show');return;}$('#player').classList.add('show');$('#playerCover').innerHTML=coverHTML(currentSong).replace('data-play="'+esc(currentSong.id)+'"','');$('#playerTitle').textContent=currentSong.title;$('#playerArtist').textContent=currentSong.artist||'Doredor';$('#toggleBtn').innerHTML=ico(playing?'pause':'play',18);const pct=audio.duration?audio.currentTime/audio.duration*100:0;$('#progressBar').style.width=pct+'%';['progressSeek','fullSeek'].forEach(id=>{const x=$('#'+id);if(x&&!isSeeking){x.max=Number.isFinite(audio.duration)?audio.duration:0;x.value=audio.currentTime||0;}});['playerElapsed','fullElapsed'].forEach(id=>{if($('#'+id))$('#'+id).textContent=formatTime(audio.currentTime);});['playerDuration','fullDuration'].forEach(id=>{if($('#'+id))$('#'+id).textContent=formatTime(audio.duration);});if($('#fullProgress'))$('#fullProgress').style.width=pct+'%';if($('#fullToggle'))$('#fullToggle').innerHTML=ico(playing?'pause':'play',24);updateRepeatShuffle();updateMediaPosition();}
  async function playSong(id){const song=songs.find(s=>String(s.id)===String(id));if(!song)return;if(String(currentSong?.id)===String(song.id)){await togglePlay();return;}const requestId=++playRequestId;queuedSongIds=queuedSongIds.filter(x=>x!==String(song.id));audio.pause();currentSong=song;playing=false;const src=safeUrl(song.audio_url||song.src);updatePlayer();if(!src){notify('Bu şarkının geçerli bir ses dosyası bağlantısı yok.');return;}audio.src=src;audio.load();updateMediaSession();try{await audio.play();if(requestId!==playRequestId)return;playing=true;if(sb&&currentUser&&!String(song.id).startsWith('demo-')){const {error}=await sb.rpc('increment_plays',{song_id:song.id});if(error)console.warn('Dinlenme sayısı güncellenemedi:',error);else song.plays=(song.plays||0)+1;}}catch(err){if(requestId!==playRequestId)return;playing=false;console.warn('Ses oynatma hatası:',err);notify('Şarkı başlatılamadı. Ses dosyasının bağlantısını veya erişimini kontrol et.');}if(requestId!==playRequestId)return;syncPlayOrder();updatePlayer();render();if($('#queueDrawer')?.classList.contains('open'))renderQueueDrawer();}
  async function togglePlay(){if(!currentSong){notify('Önce bir şarkı seç.');return;}if(!audio.src){notify('Bu örnek şarkı için ses dosyası yok.');return;}if(playing){audio.pause();playing=false;}else{try{await audio.play();playing=true;}catch{notify('Oynatma başlatılamadı.');}}updatePlayer();}
  function nextSong(direction=1){syncPlayOrder();if(direction>0&&queuedSongIds.length){const id=queuedSongIds.shift();playSong(id);renderQueueDrawer();return;}const ids=playOrder;if(!ids.length)return;let i=ids.indexOf(String(currentSong?.id));if(i<0)i=0;const n=i+direction;if(n<0)return;if(n>=ids.length){if(repeatMode===1)playSong(ids[0]);else if(repeatMode===2){seekTo(0);audio.play().catch(()=>{});}else{audio.pause();playing=false;updatePlayer();}return;}playSong(ids[n]);}
  function handleTrackEnded(){if(currentView==='reels'){changeReel(1);return;}if(repeatMode===2){seekTo(0);audio.play().catch(()=>{});return;}if(queuedSongIds.length){nextSong(1);return;}const i=playOrder.indexOf(String(currentSong?.id));if(i>=playOrder.length-1){if(repeatMode===1&&playOrder.length)playSong(playOrder[0]);else{playing=false;updatePlayer();}}else nextSong(1);}
  audio.addEventListener('play',()=>{playing=true;updatePlayer();updateMediaSession();if(currentSong)recordSongPlay(currentSong);});audio.addEventListener('pause',()=>{playing=false;updatePlayer();});audio.addEventListener('timeupdate',updatePlayer);audio.addEventListener('loadedmetadata',()=>{updatePlayer();updateMediaSession();});audio.addEventListener('durationchange',updatePlayer);audio.addEventListener('seeked',()=>{isSeeking=false;updatePlayer();updateMediaPosition();});audio.addEventListener('error',()=>{playing=false;updatePlayer();console.warn('Audio element error:',audio.error?.code,audio.error?.message);});audio.addEventListener('ended',handleTrackEnded);
  async function setSongFeedback(id,reaction){const key=String(id);if(!currentUser||!sb||key.startsWith('demo-')){if(reaction==='like'){liked.add(key);disliked.delete(key);}else if(reaction==='dislike'){disliked.add(key);liked.delete(key);}storage.set('likes',[...liked]);storage.set('dislikes',[...disliked]);return true;}try{const {error}=await sb.from('song_feedback').upsert({user_id:currentUser.id,song_id:key,reaction},{onConflict:'user_id,song_id'});if(error)throw error;if(reaction==='like'){liked.add(key);disliked.delete(key);}else{disliked.add(key);liked.delete(key);}storage.set('likes',[...liked]);storage.set('dislikes',[...disliked]);return true;}catch(err){console.warn('Şarkı tercihi kaydedilemedi:',err);notify('Tercihin kaydedilemedi. SQL güncellemesini çalıştır.');return false;}}
async function toggleLike(id){const key=String(id);const was=liked.has(key);if(was){if(sb&&currentUser&&!key.startsWith('demo-')){const {error}=await sb.from('song_feedback').delete().eq('user_id',currentUser.id).eq('song_id',key);if(error){console.warn('Beğeni kaldırılamadı:',error);notify('Beğeni kaldırılamadı.');return;}}liked.delete(key);}else{const saved=await setSongFeedback(id,'like');if(!saved)return;}storage.set('likes',[...liked]);const song=songs.find(s=>String(s.id)===key);if(song)song.likes_count=Math.max(0,(song.likes_count||0)+(was?-1:1));if(currentView!=='reels')render();}async function toggleFollow(name){if(following.has(name))following.delete(name);else following.add(name);storage.set('follows',[...following]);const user=users.find(u=>u.username===name);if(user)user.followers=Math.max(0,(user.followers||0)+(following.has(name)?1:-1));if(sb&&currentUser){try{if(following.has(name)){const target=users.find(u=>u.username===name);if(target?.id)await sb.from('follows').insert({follower_id:currentUser.id,following_id:target.id});}else{const target=users.find(u=>u.username===name);if(target?.id)await sb.from('follows').delete().eq('follower_id',currentUser.id).eq('following_id',target.id);}}catch(e){console.warn('Takip kaydedilemedi',e);}}render();}
  function openModal(title,html){$('#modal').innerHTML=`<div class="modal-head"><h2 id="modalTitle">${title}</h2><button class="close" data-action="closeModal" aria-label="Kapat">${ico('close',18)}</button></div>${html}`;$('#modalBackdrop').classList.add('open');}
  function closeModal(){$('#modalBackdrop').classList.remove('open','player-modal-open');$('#modal').classList.remove('player-modal');closeQueueDrawer();}
  function showAuth(mode='login',message=''){const signup=mode==='signup';$('#authScreen').hidden=false;$('#authScreen').innerHTML=`<div class="auth-card"><div class="brand"><span class="brand-mark">${ico('note',22)}</span>Doredor<span>.</span></div><h1>${signup?'Topluluğa katıl.':'Tekrar hoş geldin.'}</h1><p>${signup?'Müziğini paylaşmak için hesabını oluştur.':'Müzik dünyana kaldığın yerden devam et.'}</p><form id="authForm">${signup?'<div class="field"><label for="authName">Kullanıcı adı</label><input id="authName" autocomplete="username" minlength="3" maxlength="20" pattern="[a-zA-Z0-9_.]+" required placeholder="ornek_kullanici"></div>':''}<div class="field"><label for="authEmail">E-posta</label><input id="authEmail" type="email" autocomplete="email" required placeholder="ornek@mail.com"></div><div class="field"><label for="authPassword">Şifre</label><input id="authPassword" type="password" minlength="6" autocomplete="${signup?'new-password':'current-password'}" required placeholder="En az 6 karakter"></div><div class="form-error" id="authError">${esc(message)}</div><button class="btn btn-primary" type="submit">${signup?'Hesap oluştur':'Giriş yap'}</button></form><div class="auth-switch">${signup?'Zaten hesabın var mı?':'Henüz hesabın yok mu?'} <button data-authmode="${signup?'login':'signup'}">${signup?'Giriş yap':'Kaydol'}</button></div><p class="hint" style="margin-top:18px">Devam ederek topluluk kurallarını ve kullanım koşullarını kabul etmiş olursun.</p></div>`;}
  async function handleAuth(e){e.preventDefault();if(!sb){$('#authError').textContent='Supabase istemcisi yüklenemedi. İnternet bağlantını kontrol et.';return;}const signup=!!$('#authName'),email=$('#authEmail').value.trim(),password=$('#authPassword').value;const errorEl=$('#authError');errorEl.textContent='';const submit=$('button[type=submit]',$('#authForm'));submit.disabled=true;submit.textContent='Bekle...';try{let result;if(signup){const username=$('#authName').value.trim().toLowerCase();if(!/^[a-z0-9_.]{3,20}$/.test(username))throw new Error('Kullanıcı adı 3-20 karakter olmalı.');result=await sb.auth.signUp({email,password,options:{data:{username}}});}else result=await sb.auth.signInWithPassword({email,password});if(result.error)throw result.error;if(signup&&!result.data.session){errorEl.textContent='Hesap oluşturuldu. E-posta doğrulaması gerekiyorsa gelen kutunu kontrol et, sonra giriş yap.';submit.disabled=false;submit.textContent='Hesap oluştur';return;}await onSignedIn(result.data.user);}catch(err){errorEl.textContent=err.message||'İşlem tamamlanamadı.';submit.disabled=false;submit.textContent=signup?'Hesap oluştur':'Giriş yap';}}
  async function onSignedIn(user){currentUser=user;try{await loadProfile();$('#authScreen').hidden=true;await loadSongs();await loadListeningHistory();if(sb&&!messageChannel){try{messageChannel=sb.channel('doredor-live-messages').on('postgres_changes',{event:'*',schema:'public',table:'messages'},()=>{if(currentView==='messages')renderMessages();if(currentView==='chat')renderChat(chatTarget);}).subscribe();}catch(err){console.warn('Canlı mesaj bağlantısı kurulamadı:',err);}}}catch(err){console.error('Oturum verileri yüklenemedi:',err);notify('Bazı veriler yüklenemedi; demo içerik gösteriliyor.');}finally{if(currentView==='library'&&activeLibrary)await renderLibrary();else renderHome();}}
  async function loadProfile(){if(!currentUser||!sb)return;try{let {data,error}=await sb.from('profiles').select('*').eq('id',currentUser.id).maybeSingle();if(error)throw error;if(!data){const username=currentUser.user_metadata?.username||currentUser.email?.split('@')[0]||'yeni_kullanici';const ins=await sb.from('profiles').upsert({id:currentUser.id,username},{onConflict:'id'}).select().single();if(ins.error)throw ins.error;data=ins.data;}profile=data;const idx=users.findIndex(u=>u.username===data.username);const normalized={...data,followers:data.followers||0};if(idx>=0)users[idx]={...users[idx],...normalized};else users.unshift(normalized);}catch(err){console.warn('Profil bilgisi alınamadı:',err);profile={username:currentUser.user_metadata?.username||currentUser.email?.split('@')[0]||'kullanici'};notify('Profil tablosu henüz hazır değil; bazı özellikler yerel çalışacak.');}}
  let trackCatalogCache=null;
  async function loadTrackCatalog(){
    if(trackCatalogCache)return trackCatalogCache;
    try{
      const response=await fetch('./tracks.json',{cache:'no-cache'});
      if(!response.ok)throw new Error('tracks.json HTTP '+response.status);
      const data=await response.json();
      if(!Array.isArray(data))throw new TypeError('tracks.json bir JSON dizisi olmalı');
      trackCatalogCache=data.filter(track=>track&&typeof track==='object'&&track.id&&track.title).map(track=>({
        id:String(track.id),title:String(track.title),artist:String(track.artist||'Doredor üyesi'),
        genre:String(track.genre||'Diğer'),tool:String(track.tool||'AI music'),
        audio_url:safeUrl(track.audio_url),cover_url:safeUrl(track.cover_url),
        video_url:safeUrl(track.video_url),plays:Number(track.plays)||0,
        likes_count:Number(track.likes_count)||0,is_catalog:true
      }));
      return trackCatalogCache;
    }catch(err){
      console.warn('tracks.json yüklenemedi; HTML yedeği ve mevcut katalog korunuyor:',err);
      trackCatalogCache=[];
      return trackCatalogCache;
    }
  }
  async function loadSongs(){let remote=[],sponsored=new Set();const catalog=await loadTrackCatalog();if(sb){try{const {data,error}=await sb.from('songs').select('*').order('created_at',{ascending:false}).limit(100);if(error)throw error;remote=(data||[]).map(s=>({...s,artist:s.artist||users.find(u=>u.id===s.user_id)?.username||'Doredor üyesi'}));try{const {data:campaigns}=await sb.from('boost_campaigns').select('target_id').eq('target_type','song').eq('status','active').gt('ends_at',new Date().toISOString());(campaigns||[]).forEach(x=>sponsored.add(String(x.target_id)));}catch{}}catch(err){console.warn('Şarkı tablosu okunamadı:',err);}}const merged=[...DEMO_SONGS,...catalog,...localSongs,...remote];songs=merged.filter((song,index,all)=>all.findIndex(item=>String(item.id)===String(song.id))===index).map(s=>({...s,is_sponsored:sponsored.has(String(s.id))}));syncPlayOrder();if(shuffleEnabled)setShuffle(true);}
  async function uploadSong(e){e.preventDefault();const err=$('#uploadError');err.textContent='';const file=$('#songFile').files[0],cover=$('#coverFile').files[0],video=$('#videoFile').files[0],chorus_start=Math.max(0,Number($('#chorusStart').value)||0),chorus_end=Math.max(0,Number($('#chorusEnd').value)||0),title=$('#songTitle').value.trim(),genre=$('#songGenre').value,tool=$('#songTool').value,lyrics=$('#songLyrics').value.trim();if(!file||!title||!genre||!$('#rightsCheck').checked){err.textContent='Ses dosyası, şarkı adı, tür ve paylaşım onayı zorunludur.';return;}if(file.size>25*1024*1024){err.textContent='Ses dosyası 25 MB sınırını aşamaz.';return;}if(!file.type.startsWith('audio/')){err.textContent='Lütfen geçerli bir ses dosyası seç.';return;}if(cover&&(!cover.type.startsWith('image/')||cover.size>5*1024*1024)){err.textContent='Kapak görseli resim olmalı ve 5 MB sınırını aşmamalı.';return;}if(video&&(!video.type.startsWith('video/')||video.size>50*1024*1024)){err.textContent='Video MP4/WebM olmalı ve 50 MB sınırını aşmamalı.';return;}if(chorus_end&&chorus_end<=chorus_start){err.textContent='Kesit bitişi başlangıçtan büyük olmalı.';return;}if(!currentUser||!sb){err.textContent='Şarkı yüklemek için giriş yapmalısın.';return;}const submit=$('button[type=submit]',$('#uploadForm'));submit.disabled=true;submit.textContent='Yükleniyor...';try{const audioPath=`${currentUser.id}/${Date.now()}-${file.name.replace(/[^a-zA-Z0-9._-]/g,'_')}`;const {error:audioErr}=await sb.storage.from('music').upload(audioPath,file,{contentType:file.type,upsert:false});if(audioErr)throw audioErr;const {data:audioData}=sb.storage.from('music').getPublicUrl(audioPath);let coverUrl=null;if(cover){const coverPath=`${currentUser.id}/${Date.now()}-${cover.name.replace(/[^a-zA-Z0-9._-]/g,'_')}`;const {error:coverErr}=await sb.storage.from('covers').upload(coverPath,cover,{contentType:cover.type,upsert:false});if(coverErr)throw coverErr;coverUrl=sb.storage.from('covers').getPublicUrl(coverPath).data.publicUrl;}let videoUrl=null;if(video){const videoPath=`${currentUser.id}/${Date.now()}-${video.name.replace(/[^a-zA-Z0-9._-]/g,'_')}`;const {error:videoErr}=await sb.storage.from('reel-videos').upload(videoPath,video,{contentType:video.type,upsert:false});if(videoErr)throw videoErr;videoUrl=sb.storage.from('reel-videos').getPublicUrl(videoPath).data.publicUrl;}const payload={user_id:currentUser.id,title,genre,chorus_start,chorus_end:chorus_end||null,video_url:videoUrl,artist:profile?.username||'Doredor üyesi',tool,audio_url:audioData.publicUrl,cover_url:coverUrl,lyrics,plays:0,likes_count:0};const {data,error}=await sb.from('songs').insert(payload).select().single();if(error)throw error;songs.unshift({...data,artist:payload.artist});notify('Şarkın Doredor’da! 🎉');currentView='home';renderHome();}catch(ex){console.error(ex);err.textContent=ex.message||'Yükleme başarısız. Supabase tablo ve Storage ayarlarını kontrol et.';}finally{submit.disabled=false;submit.innerHTML=`${ico('upload',17)} Şarkıyı paylaş`;}}
  function editProfile(){openModal('Profili düzenle',`<form id="profileForm"><div class="field"><label for="editBio">Biyografi</label><textarea id="editBio" maxlength="180" placeholder="Müzik yolculuğunu anlat...">${esc(profile?.bio||'')}</textarea></div><div class="field"><label for="editAvatar">Profil fotoğrafı URL'si (isteğe bağlı)</label><input id="editAvatar" type="url" value="${esc(profile?.avatar_url||'')}" placeholder="https://..."></div><div class="form-error" id="profileError"></div><button class="btn btn-primary" type="submit">Kaydet</button></form>`);}
  async function saveProfile(e){e.preventDefault();if(!currentUser||!sb)return;const bio=$('#editBio').value.trim(),avatar_url=$('#editAvatar').value.trim();const {data,error}=await sb.from('profiles').upsert({id:currentUser.id,username:profile?.username||currentUser.user_metadata?.username||currentUser.email.split('@')[0],bio,avatar_url},{onConflict:'id'}).select().single();if(error){$('#profileError').textContent=error.message;return;}profile=data;const u=users.find(x=>x.username===profile.username);if(u)Object.assign(u,profile);closeModal();notify('Profilin güncellendi.');renderProfile(profile.username);}
  function openChat(name){chatTarget=name;renderChat(name);}
async function sendMessage(e){e.preventDefault();const input=$('#chatInput'),body=input.value.trim();if(!body||!currentUser||!sb)return;const target=users.find(u=>u.username===chatTarget);if(!target?.id){notify('Kullanıcı bilgisi bulunamadı.');return;}
// Mesajın accepted/pending durumu istemcide tahmin edilmez; BEFORE INSERT trigger alıcının takip ilişkisine ve kabul edilmiş sohbete göre belirler.
const {data,error}=await sb.from('messages').insert({sender_id:currentUser.id,recipient_id:target.id,room:'direct',body}).select('status').single();if(error){notify('Mesaj gönderilemedi: '+error.message);return;}if(data?.status==='pending'){notify('Mesaj isteği olarak gönderildi.');renderMessages();}else renderChat(chatTarget);}async function logout(){if(sb)await sb.auth.signOut();currentUser=null;profile=null;currentSong=null;audio.pause();playing=false;updatePlayer();showAuth('login');}
  document.addEventListener('click',async e=>{const back=e.target.closest('[data-library-back]');if(back){if(libraryRouteActive)history.back();else{activeLibrary='';renderHome();}return;}const library=e.target.closest('[data-library]');if(library){selectedGenre='';openLibrary(library.dataset.library);return;}const tab=e.target.closest('[data-msg-tab]');if(tab){messageTab=tab.dataset.msgTab;renderMessages();return;}const accept=e.target.closest('[data-accept-request]');if(accept){if(sb&&currentUser){const {error}=await sb.from('messages').update({status:'accepted'}).eq('id',accept.dataset.acceptRequest).eq('recipient_id',currentUser.id);if(error)notify('İstek kabul edilemedi: '+error.message);}renderMessages();return;}const reelAction=e.target.closest('[data-reel-action]')?.dataset.reelAction;if(reelAction){if(reelAction==='next')changeReel(1);if(reelAction==='prev')changeReel(-1);if(reelAction==='like'&&reelCurrent()){toggleLike(reelCurrent().id);renderReels();}if(reelAction==='dislike'&&reelCurrent()){await setSongFeedback(reelCurrent().id,'dislike');changeReel(1);}return;}const action=e.target.closest('[data-action]')?.dataset.action;if(action){if(currentView==='reels'&&action!=='reels'){clearInterval(reelTimer);reelTimer=null;}if(action==='home'){selectedGenre='';if(libraryRouteActive){libraryRouteActive=false;history.replaceState({},'',location.pathname+location.search);}currentView='home';renderHome();}if(action==='loginLibrary')showAuth('login','Kütüphaneni görmek için giriş yap.');if(action==='discover'){searchTerm='';renderDiscover();}if(action==='reels'){renderReels();}if(action==='upload'){if(!currentUser){showAuth('login','Şarkı yüklemek için önce giriş yap.');return;}renderUpload();}if(action==='profile'){if(!currentUser){showAuth();return;}renderProfile(profile?.username);}if(action==='messages'){if(!currentUser){showAuth();return;}renderMessages();}if(action==='settings'){if(!currentUser){showAuth();return;}renderSettings();}if(action==='togglePlay')togglePlay();if(action==='openPlayer')openFullPlayer();if(action==='next')nextSong(1);if(action==='previous')nextSong(-1);if(action==='closeModal')closeModal();if(action==='editProfile')editProfile();if(action==='boost-profile'){boostTarget={type:'profile',id:currentUser?.id||''};renderBoost();}if(action==='clearCache'){try{localStorage.removeItem('doredor:preferences');Object.assign(preferences,{autoplay:false,notifications:true,reduceMotion:false,dataSaver:false});storage.set('preferences',preferences);document.documentElement.classList.remove('reduce-motion');notify('Yerel tercihler sıfırlandı.');renderSettings();}catch{notify('Sıfırlama başarısız.');}}if(action==='logout')logout();if(currentView!=='reels')updatePlayer();}
    const boostSong=e.target.closest('[data-boost-song]');if(boostSong){boostTarget={type:'song',id:boostSong.dataset.boostSong};renderBoost();return;}const genre=e.target.closest('[data-genre]');if(genre){selectedGenre=genre.dataset.genre;currentView==='discover'?renderDiscover():renderHome();return;}const play=e.target.closest('[data-play]');if(play)playSong(play.dataset.play);
    const like=e.target.closest('[data-like]');if(like)toggleLike(like.dataset.like);
    const follow=e.target.closest('[data-follow]');if(follow)toggleFollow(follow.dataset.follow);
    const user=e.target.closest('[data-user]');if(user){const name=user.dataset.user;if(name==='sen'&&profile)renderProfile(profile.username);else renderProfile(name);}
    const chat=e.target.closest('[data-chat]');if(chat)openChat(chat.dataset.chat);
    const message=e.target.closest('[data-message]');if(message)openChat(message.dataset.message);
    const authMode=e.target.closest('[data-authmode]');if(authMode)showAuth(authMode.dataset.authmode);
  });
  window.addEventListener('popstate',()=>{if(libraryRouteActive){libraryRouteActive=false;activeLibrary='';renderHome();}});
  document.addEventListener('submit',async e=>{if(e.target.id==='authForm')handleAuth(e);if(e.target.id==='uploadForm')uploadSong(e);if(e.target.id==='profileForm')saveProfile(e);if(e.target.id==='chatForm')sendMessage(e);if(e.target.id==='postForm'){e.preventDefault();const content=$('#postContent').value.trim();if(content&&currentUser&&sb){const btn=$('button[type=submit]',e.target);btn.disabled=true;sb.from('profile_posts').insert({user_id:currentUser.id,content}).then(({error})=>{if(error){$('#postError').textContent=error.message;btn.disabled=false;}else{notify('Gönderin paylaşıldı.');renderProfile(profile?.username);}});}else if(content){localPosts.unshift({username:profile?.username||'sen',content,created_at:new Date().toISOString()});storage.set('posts',localPosts);renderProfile(profile?.username);}}if(e.target.id==='globalChatForm'){e.preventDefault();const body=$('#globalChatInput').value.trim();if(body&&currentUser&&sb){const btn=$('button[type=submit]',e.target);btn.disabled=true;const {error}=await sb.from('messages').insert({sender_id:currentUser.id,room:'global',body});if(error){notify('Global mesaj gönderilemedi: '+error.message);btn.disabled=false;}else renderMessages();}}});
  document.addEventListener('change',e=>{const key=e.target.dataset.setting;if(key){preferences[key]=e.target.checked;storage.set('preferences',preferences);document.documentElement.classList.toggle('reduce-motion',!!preferences.reduceMotion);notify('Tercih kaydedildi.');}});
  function applyGlobalSearch(value){searchTerm=value;$('#globalSearch')?.closest('.top-search')?.classList.toggle('has-value',!!value);if(currentView==='home'||currentView==='discover'){renderDiscover();const input=$('#globalSearch');if(input){input.value=value;input.focus();input.setSelectionRange(value.length,value.length);}}}
  $('#globalSearch').addEventListener('input',e=>applyGlobalSearch(e.target.value));
  $('#globalSearch').addEventListener('keydown',e=>{if(e.key==='Enter'){searchTerm=e.target.value;renderDiscover();$('#discoverSearch')?.focus();}});
  $('#clearSearch').addEventListener('click',()=>{searchTerm='';$('#globalSearch').value='';$('#globalSearch').closest('.top-search').classList.remove('has-value');renderHome();});
  document.addEventListener('input',e=>{if(e.target.id==='discoverSearch'){searchTerm=e.target.value;const global=$('#globalSearch');if(global){global.value=searchTerm;global.closest('.top-search').classList.toggle('has-value',!!searchTerm);}const pos=e.target.selectionStart;renderDiscover();const next=$('#discoverSearch');next?.focus();next?.setSelectionRange(pos,pos);}});
  function openFullPlayer(){if(!currentSong){notify('Önce bir şarkı seç.');return;}const cover=safeUrl(currentSong.cover_url||currentSong.cover)||getDefaultCover(currentSong);openModal('Şimdi çalıyor',`<div class="full-player" id="fullPlayer"><div class="full-player-art"><img src="${esc(cover)}" alt=""></div><h2>${esc(currentSong.title)}</h2><p>${esc(currentSong.artist||'Doredor')}</p><div class="full-seek-wrap"><div class="seek-times"><span id="fullElapsed">${formatTime(audio.currentTime)}</span><span id="fullDuration">${formatTime(audio.duration)}</span></div><input id="fullSeek" class="seek-range" type="range" min="0" max="${Number.isFinite(audio.duration)?audio.duration:0}" step="0.1" value="${audio.currentTime||0}" aria-label="Şarkıda konum"></div><div class="full-player-actions"><button data-pact="back" aria-label="10 saniye geri">${ico('rewind',22)}</button><button data-action="previous" aria-label="Önceki">${ico('prev',22)}</button><button class="big-play" id="fullToggle" data-action="togglePlay">${ico(playing?'pause':'play',24)}</button><button data-action="next" aria-label="Sonraki">${ico('next',22)}</button><button data-pact="forward" aria-label="10 saniye ileri">${ico('fast-forward',22)}</button></div><div class="full-player-modes"><button id="fullShuffle" data-pact="shuffle" aria-label="Karıştır">${ico('shuffle',20)}</button><button id="fullRepeat" data-pact="repeat" aria-label="Tekrar">${ico('repeat',20)}</button><button data-pact="queue" class="queue-open-btn">${ico('list-music',18)} Sıradaki / Önerilenler</button></div><div class="queue-drawer" id="queueDrawer"><div class="queue-drawer-shade" data-qclose></div><section class="queue-drawer-panel"><div class="queue-drawer-handle"></div><div class="queue-drawer-head"><b>Sıradaki şarkılar</b><button data-qclose aria-label="Kapat">${ico('close',18)}</button></div><div class="queue-tabs"><button data-qtab="next" class="active">Sıradaki</button><button data-qtab="recommended">Önerilenler</button></div><div class="queue-list" id="queueNextList"></div><div class="queue-list" id="queueRecommendedList" hidden></div></section></div></div>`);$('#modalBackdrop').classList.add('player-modal-open');$('#modal').classList.add('player-modal');updatePlayer();renderQueueDrawer();}
  $('#playerCover').addEventListener('click',openFullPlayer);$('#playerTitle').addEventListener('click',openFullPlayer);$('#playerArtist').addEventListener('click',openFullPlayer);
  document.addEventListener('click',e=>{const a=e.target.closest('[data-pact]')?.dataset.pact;if(a){if(a==='back')skipSeconds(-10);if(a==='forward')skipSeconds(10);if(a==='repeat')cycleRepeat();if(a==='shuffle')setShuffle(!shuffleEnabled);if(a==='queue')openQueueDrawer();return;}const t=e.target.closest('[data-qtab]');if(t){openQueueDrawer(t.dataset.qtab);return;}if(e.target.closest('[data-qclose]')){closeQueueDrawer();return;}const add=e.target.closest('[data-qadd]');if(add){queueSong(add.dataset.qadd);return;}const rem=e.target.closest('[data-qremove]');if(rem){queuedSongIds=queuedSongIds.filter(x=>x!==String(rem.dataset.qremove));renderQueueDrawer();return;}const play=e.target.closest('[data-qplay]');if(play){playSong(play.dataset.qplay);closeQueueDrawer();return;}});
  document.addEventListener('input',e=>{if(e.target.matches('#progressSeek,#fullSeek')){isSeeking=true;const n=Number(e.target.value)||0;const elapsed=e.target.id==='progressSeek'?$('#playerElapsed'):$('#fullElapsed');if(elapsed)elapsed.textContent=formatTime(n);seekTo(n);}});document.addEventListener('change',e=>{if(e.target.matches('#progressSeek,#fullSeek')){seekTo(e.target.value);isSeeking=false;}});
  let playerTouchY=0;$('#modalBackdrop').addEventListener('touchstart',e=>{playerTouchY=e.touches[0].clientY;},{passive:true});$('#modalBackdrop').addEventListener('touchend',e=>{if(!$('#queueDrawer')?.classList.contains('open')){if(playerTouchY-e.changedTouches[0].clientY>55)openQueueDrawer();return;}if(playerTouchY-e.changedTouches[0].clientY< -55)closeQueueDrawer();},{passive:true});
  $('#modalBackdrop').addEventListener('click',e=>{if(e.target===$('#modalBackdrop'))closeModal();});
  document.addEventListener('keydown',e=>{if(e.key==='Escape')closeModal();});
  async function boot(){
    if('serviceWorker' in navigator){
      window.addEventListener('load',()=>navigator.serviceWorker.register('./service-worker.js').catch(err=>console.info('Service worker etkin değil:',err)));
    }
    // Render the demo feed immediately; session restoration must never block the app shell.
    songs=[...DEMO_SONGS];
    users=[...DEMO_USERS];
    renderHome();
    const catalog=await loadTrackCatalog();
    if(catalog.length){songs=[...DEMO_SONGS,...catalog];renderHome();}
    if(!sb)return;
    try{
      sb.auth.onAuthStateChange((event,session)=>{
        if(event==='SIGNED_IN'&&session?.user)onSignedIn(session.user);
        if(event==='SIGNED_OUT'){currentUser=null;profile=null;songs=[...DEMO_SONGS];users=[...DEMO_USERS];showAuth('login');renderHome();}
      });
      const {data,error}=await sb.auth.getSession();
      if(error)throw error;
      if(data.session?.user)await onSignedIn(data.session.user);
    }catch(err){
      console.warn('Oturum geri yüklenemedi; demo akışı açık kalacak:',err);
    }
  }
  boot();
