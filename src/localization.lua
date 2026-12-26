-- WH3 uses ge, sp, cz, br, kr, cn (Simplified) and zh (Traditional).
local languages={
    en={
        compact="Select", native="Teleport", action="Teleport", select="Select a lord", wait="Awaiting battle", blocked="Unavailable",
        hint="Select an army on the map and open the mission.", unavailable="Teleport unavailable"
    },
    ru={
        compact="Выберите", native="Телепортация", action="Телепорт", select="Выберите лорда", wait="Ожидание боя", blocked="Недоступно",
        hint="Выберите армию на карте и откройте задание.", unavailable="Телепорт недоступен"
    },
    fr={
        compact="Choisir", native="Téléportation", action="Téléporter", select="Choisir un seigneur", wait="En attente", blocked="Indisponible",
        hint="Sélectionnez une armée sur la carte, puis ouvrez la mission.", unavailable="Téléportation indisponible"
    },
    ge={
        compact="Auswählen", native="Teleportieren", action="Teleportieren", select="Kommandant wählen", wait="Warte auf Schlacht", blocked="Nicht verfügbar",
        hint="Wählt eine Armee auf der Karte aus und öffnet die Mission.", unavailable="Teleportation nicht verfügbar"
    },
    it={
        compact="Scegli", native="Teletrasporto", action="Teletrasporta", select="Scegli un lord", wait="In attesa", blocked="Non disponibile",
        hint="Seleziona un'armata sulla mappa e apri la missione.", unavailable="Teletrasporto non disponibile"
    },
    sp={
        compact="Elegir", native="Teletransporte", action="Teletransportar", select="Elige un señor", wait="En espera", blocked="No disponible",
        hint="Selecciona un ejército en el mapa y abre la misión.", unavailable="Teletransporte no disponible"
    },
    br={
        compact="Escolher", native="Teletransporte", action="Teletransportar", select="Escolha um lorde", wait="Aguardando", blocked="Indisponível",
        hint="Selecione um exército no mapa e abra a missão.", unavailable="Teletransporte indisponível"
    },
    pl={
        compact="Wybierz", native="Teleportacja", action="Teleportuj", select="Wybierz lorda", wait="Oczekiwanie", blocked="Niedostępne",
        hint="Wybierz armię na mapie i otwórz misję.", unavailable="Teleportacja niedostępna"
    },
    cz={
        compact="Vybrat", native="Teleportace", action="Teleportovat", select="Vyberte lorda", wait="Čekání na bitvu", blocked="Nedostupné",
        hint="Vyberte armádu na mapě a otevřete misi.", unavailable="Teleportace není dostupná"
    },
    tr={
        compact="Seç", native="Işınlan", action="Işınla", select="Lord seç", wait="Savaş bekleniyor", blocked="Kullanılamıyor",
        hint="Haritada bir ordu seçin ve görevi açın.", unavailable="Işınlanma kullanılamıyor"
    },
    kr={
        compact="선택", native="순간이동", action="순간이동", select="군주 선택", wait="전투 대기 중", blocked="사용 불가",
        hint="지도에서 군대를 선택한 후 임무를 여세요.", unavailable="순간이동할 수 없습니다."
    },
    cn={
        compact="选择", native="传送", action="传送", select="选择领主", wait="等待战斗", blocked="不可用",
        hint="在地图上选择一支军队，然后打开任务。", unavailable="无法传送。"
    },
    zh={
        compact="選擇", native="傳送", action="傳送", select="選擇領主", wait="等待戰鬥", blocked="無法使用",
        hint="在地圖上選擇一支軍隊，然後開啟任務。", unavailable="無法傳送。"
    }
}
local aliases={
    de="ge", es="sp", pt="br",cs="cz",ko="kr",tw="zh",
    english="en",russian="ru",german="ge",french="fr",spanish="sp",italian="it",
    brazilian="br",portuguese="br",polish="pl",czech="cz",turkish="tr",korean="kr",
    schinese="cn",tchinese="zh",simplified_chinese="cn",traditional_chinese="zh"
}
local function get_language(value)
    local k=tostring(value or ""):lower():gsub("%s+",""):gsub("-","_")
    if k:match("^zh_hans") or k=="zh_cn" or k=="zh_sg" then return "cn" end
    local prefix=k:match("^[a-z]+") or ""
    k=aliases[k] or aliases[prefix] or prefix
    return languages[k] and k or "en"
end
local loc=languages.en

-- Lua 5.1 has no utf8 library. Keep accent marks and joined glyphs together.
local function segments(s)
    local result,join={},false
    for ch in s:gmatch("[^\128-\191][\128-\191]*") do
        local a,b,c,d=ch:byte(1,4)
        local cp=a
        if d then cp=(a%8)*262144+(b%64)*4096+(c%64)*64+d%64
        elseif c then cp=(a%16)*4096+(b%64)*64+c%64
        elseif b then cp=(a%32)*64+b%64 end
        local combining=(cp>=0x300 and cp<=0x36f) or cp==0x200d or
            (cp>=0xfe00 and cp<=0xfe0f) or (cp>=0x1f3fb and cp<=0x1f3ff)
        if #result>0 and (combining or join) then
            result[#result]=result[#result]..ch
        else
            result[#result+1]=ch
        end
        join=(cp==0x200d)
    end
    return result
end
local function estimate(s)
    local w=0
    for _,ch in ipairs(segments(s)) do
        local byte=ch:byte()
        if ch:match("^[ ilI'%.%-]$") then w=w+6
        elseif ch=="·" then w=w+7
        elseif ch:match("^[WM]$") or ch=="…" or byte>=225 then w=w+21
        elseif ch:match("^[A-Z]$") or byte>=192 then w=w+13
        else w=w+12 end
    end
    return w
end
local function label_width(t,b)
    local inner=tonumber(try(function() return t:Width() end)) or 0
    local outer=tonumber(try(function() return b:Width() end)) or 0
    if inner<=0 then inner=205 end
    if outer>0 then inner=math.min(inner,outer) end
    return math.max(1,math.floor(inner*0.96))
end
local function measure(t,s) return t:TextDimensionsForText(s) end
local function fitter(t,width)
    local ok,w,h=pcall(measure,t,"M")
    local native=ok and type(w)=="number" and w>0 and w<width and type(h)=="number" and h>0
    return function(s)
        if native then
            local good,x,y=pcall(measure,t,s)
            if good and type(x)=="number" and x>0 and type(y)=="number" and y>0 then
                return x<=width and y<=h*1.35
            end
        end
        return estimate(s)<=width
    end
end
local function shortened(fits,prefix,parts,min)
    local low,high,best=min,#parts-1,nil
    while low<=high do
        local n=math.floor((low+high)/2)
        local label=prefix..table.concat(parts,"",1,n):gsub("[%s'%-]+$","").."…"
        if fits(label) then best=label; low=n+1 else high=n-1 end
    end
    return best
end
local function fit_status(fits,label,compact)
    if fits(label) then return label end
    if compact and fits(compact) then return compact end
    return shortened(fits,"",segments(compact or label),1) or "…"
end
local function fit_lord(fits,full)
    local name=full:gsub("%s+"," "):gsub("^ ",""):gsub(" $","")
    local prefix=loc.action.." · "
    if fits(prefix..name) then return prefix..name end
    local tight=loc.action.." "..name
    if fits(tight) then return tight end
    if fits(name) then return name end
    local parts=segments(name)
    local compact=shortened(fits,prefix,parts,4)
    if compact then return compact end
    -- Keep the army identifiable if a long verb leaves too little room.
    -- The tooltip always contains the action, the full name and any price.
    return shortened(fits,"",parts,1) or "…"
end
