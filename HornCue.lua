-- Hunting Horn Perfect Performance Visual Aid 1.7.2 | Monster Hunter Wilds, REFramework
-- 狩猎笛完美演奏视觉辅助
-- Read-only sampling. No hooks, input, offsets or parameter edits.
-- 两条白圈标出提示区间，青圈从内向外穿过。集中音击每个青圈对应一个音符。
local FILE = "HornCue.json"
local TRAVEL = 0.800
local min,max,floor = math.min,math.max,math.floor
local function finite(v)
    return type(v)=="number" and v==v and math.abs(v)<1e7
end
local function clamp(x,a,b) return min(b,max(a,x)) end
local function ms(t) return floor(1000*t+0.5) end
-- Initial times from entry into cAimHitLive to each note, in milliseconds.
local SEED = {1376,1767,2125,2518,2888}
local function validPattern(t)
    if type(t)~="table" or #t~=#SEED or not finite(t[1]) or t[1]<200 or t[1]>5000 then return false end
    for i=2,#t do
        if not finite(t[i]) or t[i]-t[i-1]<160 or t[i]-t[i-1]>1200 then return false end
    end
    return true
end
-- Separate references: loop entry for encore, note-window entry for focus.
local SWING_LEAD, MIN_GAP = 0.620,20
local defaults = {
    enabled=true,x=50,y=64,scale=100,opacity=100,chinese=false,focus=true,
    ringsVersion=7,encoreStartMs=60,encoreEndMs=330,focusShiftMs=0,
    focusStartMs=0,focusEndMs=220,
}
local ranges = {x={0,100},y={0,100},scale={35,300},opacity={30,100},
                encoreStartMs={0,780},encoreEndMs={20,800},focusShiftMs={-300,300},
                focusStartMs={-150,300},focusEndMs={20,340}}
local function settings(input)
    local t={}
    if type(input)~="table" then input={} end
    for k,def in pairs(defaults) do
        local v=input[k]
        if ranges[k] and finite(v) then
            t[k]=clamp(v,ranges[k][1],ranges[k][2])
            if k~="x" and k~="y" then t[k]=floor(t[k]) end
        elseif type(v)=="boolean" and type(def)=="boolean" then t[k]=v
        else t[k]=def end
    end
    if input.ringsVersion==nil then t.focus=true end
    -- Replace the old factory settings, including saved copies. Preserve
    -- deliberate overrides to either boundary and all existing focus marks.
    if not finite(input.ringsVersion) or input.ringsVersion<5 then
        if t.encoreStartMs==180 then t.encoreStartMs=defaults.encoreStartMs end
        if t.encoreEndMs==320 then t.encoreEndMs=defaults.encoreEndMs end
    end
    if t.encoreEndMs<t.encoreStartMs+MIN_GAP then
        t.encoreStartMs,t.encoreEndMs=defaults.encoreStartMs,defaults.encoreEndMs
    end
    if t.focusEndMs<t.focusStartMs+MIN_GAP then
        t.focusStartMs,t.focusEndMs=defaults.focusStartMs,defaults.focusEndMs
    end
    t.focusMarks=validPattern(input.focusMarks) and input.focusMarks or SEED
    t.frameHints={}
    if type(input.frameHints)=="table" then
        local count=0
        for k,v in pairs(input.frameHints) do
            if type(k)=="string" and #k<=96 and k:match("^c[%w_/%-]+$") and
               finite(v) and v>=100 and v<=5000 and count<96 then
                t.frameHints[k]=floor(v+0.5)
                count=count+1
            end
        end
    end
    return t
end
local loaded,data=pcall(json.load_file,FILE)
local cfg=settings(loaded and data or nil)
local function makeBand(focus,leadOverride)
    local kind,lead=focus and "focus" or "encore",focus and TRAVEL or leadOverride or SWING_LEAD
    local a,z=cfg[kind.."StartMs"]/1000,cfg[kind.."EndMs"]/1000
    return {a=a,z=z,inner=(lead+a)/TRAVEL,outer=(lead+z)/TRAVEL,kind=kind,lead=lead}
end
local function limits(key)
    local lo,hi=ranges[key][1],ranges[key][2]
    if key=="encoreStartMs" then hi=min(hi,cfg.encoreEndMs-MIN_GAP)
    elseif key=="encoreEndMs" then lo=max(lo,cfg.encoreStartMs+MIN_GAP)
    elseif key=="focusStartMs" then hi=min(hi,cfg.focusEndMs-MIN_GAP)
    elseif key=="focusEndMs" then lo=max(lo,cfg.focusStartMs+MIN_GAP) end
    return lo,hi
end
local dirtyAt,saveError,previewAt,drag
local function save()
    if not dirtyAt then return end
    local ok,ret=pcall(json.dump_file,FILE,cfg)
    saveError=not ok or ret==false
    dirtyAt=nil
end
re.on_config_save(save)
local function tr(zh,en) return cfg.chinese and zh or en end
-- Detect the swing without displaying the HUD yet. Only a real loop may merge.

local preparation = {
    cMStart=true, cMStart1=true, cMStart1FrontOnly=true,
    cMStart1_SP_00=true, cMStart1_SP_01=true,
    cMStart1_SP_00_FrontOnly=true, cMStart1_SP_01_FrontOnly=true,
    cMStart2=true, cMStart3=true,
    cJumpMStart=true, cJumpM_StartLand=true,
}
-- Special draw actions can own the whole wind-up, up to cMWait/cMMove.
-- Plain cWpOn, cWpMoveOn and cWpStepOn are not performances.
local drawStarts={cWpSpOn=true,cWpMoveSpOn=true,cWpStepSpOn=true}
for name in pairs(drawStarts) do preparation[name]=true end
local songs = {cMWait=true,cMMove=true}
-- Some builds may expose a typed direction field on the action. Only
-- accept an unambiguous instance field with the exact Wp05 enum type.
-- A missing or ambiguous field never blocks motion-based tracking.
local dirFields={}
local dirCodes={[0]="F",[1]="B",[2]="L",[3]="R",[4]="N",[5]="U"}
local function actionDirection(action,td,name)
    if dirFields[name]==nil then
        dirFields[name]=false
        local found
        for level=1,6 do
            if not td then break end
            for _,f in ipairs(td:get_fields()) do
                if not f:is_static() and f:get_type():get_full_name()=="app.Wp05Def.DIR_TYPE" then
                    if found then return end
                    found=f
                end
            end
            td=td:get_parent_type()
        end
        dirFields[name]=found or false
    end
    if dirFields[name] then return dirCodes[dirFields[name]:get_data(action)] end
end
-- Rotate two plain Lua snapshots. Never retain the character, weapon or
-- animation layer across frames. Only fetch the data used by this action.
local prev,run
local snapshots={{},{}}
local function snapshot(name,id)
    local s=prev==snapshots[1] and snapshots[2] or snapshots[1]
    s.action,s.id,s.song,s.prep=name,id,songs[name],preparation[name]
    s.focus,s.open,s.step,s.notes=nil,nil,nil,nil
    s.dir,s.bank,s.mot,s.frame,s.key,s.last=nil,nil,nil,nil,nil,nil
    s.count,s.stock,s.playedCount,s.available=nil,nil,nil,nil
    return s
end
local function reset()
    prev,run=nil,nil
end
local function actionName(hunter)
    local ctrl=hunter:call("get_BaseActionController")
    local action=ctrl and ctrl:call("get_CurrentAction")
    if not action then return end
    local td=action:get_type_definition()
    local name=td:get_name()
    if not (songs[name] or preparation[name] or name=="cAimHitLive") then
        name=name:match("([%w_]+)$")
    end
    return name,action,td
end
local function sampleMotion(hunter,s)
    local m=hunter:call("get_MotionComponent")
    local layer=m and m:call("getLayer",0)
    if not layer then return end
    local bank=layer:call("get_MotionBankID")
    local mot=layer:call("get_MotionID")
    local frame=layer:call("get_Frame")
    if not (finite(bank) and finite(mot) and finite(frame) and frame>=0) then return end
    s.bank,s.mot,s.frame=bank,mot,frame
    if prev and prev.id==s.id and prev.action==s.action and prev.bank==bank and prev.mot==mot then
        s.key,s.last=prev.key,prev.last
    else
        s.key=s.action.."/"..bank.."/"..mot
    end
    if (s.song or drawStarts[s.action]) and not s.last then
        local ok,last=pcall(layer.call,layer,"get_EndFrame")
        if ok and finite(last) and last>0 and last<1000 then s.last=last end
    end
end

-- The timing bounds and tempo belong to this attack. The position of
-- the incoming note is the only value that has to be sampled each tick.
local focusParams={}
local function focusData(pm,wp,s)
    local p=focusParams
    if not prev or not prev.focus or prev.id~=s.id then
        p.lo,p.hi,p.step,p.notes=nil,nil,nil,nil
    end
    if not p.lo then
        local catalog=pm:call("get_Catalog")
        local param=catalog and catalog:call("getWeaponActionParam",5)
        if not param then return end
        local _,bpm=pcall(param.get_field,param,"_MusicGameBPM")
        local _,parts=pcall(param.get_field,param,"_MusicGameBeatNotes")
        local _,notes=pcall(param.get_field,param,"_MusicGameLastNotesNum")
        if finite(bpm) and finite(parts) and bpm>0 and parts>0 then
            local step=60/bpm/parts
            if step>=0.16 and step<=1.20 then p.step=step end
        end
        if finite(notes) and notes>=1 and notes<=12 then p.notes=floor(notes) end
        s.step,s.notes=p.step,p.notes
        local bounds=param:get_field("_MusicGameJustTimingRate")
        if not bounds or not finite(bounds.x) or not finite(bounds.y) or
           bounds.x<=0 or bounds.y<=bounds.x then return end
        p.lo,p.hi=bounds.x,bounds.y
    end
    s.step,s.notes=p.step,p.notes
    local ok,mg=pcall(wp.get_field,wp,"_MusicGame")
    if not ok or not mg then mg=wp:call("get_MusicGame") end
    local rate=mg and mg:get_field("NearNotesRate")
    if finite(rate) then return rate>=p.lo and rate<=p.hi end
end

-- Ring buffer APIs differ between builds. Only inspect count members:
-- never confuse the fixed buffer's capacity with the number of melodies.
local countReaders={}
local function stockCount(wp,getter)
    if countReaders[getter]==false then return end
    local buffer=wp:call(getter)
    if not buffer then return end
    local reader=countReaders[getter]
    if reader==nil then
        local td=buffer:get_type_definition()
        countReaders[getter]=false
        for _,name in ipairs({"get_Count","get_Num","get_CurrentCount","get_UsedCount"}) do
            local m=td:get_method(name)
            if m and m:get_num_params()==0 then
                reader=function(obj) return m:call(obj) end
                break
            end
        end
        if not reader and td.get_field then
            for _,name in ipairs({"_Count","_Num","<Count>k__BackingField"}) do
                local field=td:get_field(name)
                if field then reader=function(obj) return field:get_data(obj) end break end
            end
        end
        if reader then countReaders[getter]=reader end
    end
    local v=reader and reader(buffer)
    if finite(v) and v>=0 and v<=3 then return v end
end
local function sampleQueues(wp,s)
    local ok,n=pcall(stockCount,wp,"get_MusicStockBuff")
    if ok then s.stock=n end
    ok,n=pcall(stockCount,wp,"get_PlayedStockBuff")
    if ok then s.playedCount=n end
    ok,n=pcall(wp.call,wp,"get_IsAvailableMusic")
    if ok and type(n)=="boolean" then s.available=n end
end
local function readGame()
    local pm=sdk.get_managed_singleton("app.PlayerManager")
    local player=pm and pm:call("getMasterPlayer")
    local hunter=player and player:call("get_Character")
    if not hunter then return nil,0.25 end
    if hunter:call("get_WeaponType")~=5 then return nil,0.10 end

    local name,action,td=actionName(hunter)
    local focus=name=="cAimHitLive" and cfg.focus
    if not (preparation[name] or songs[name] or focus) then
        return nil,0,name=="cAimStub"
    end
    local wp=hunter:call("get_WeaponHandling")
    if not wp then return end
    local id=wp:get_address()
    local same=prev and prev.id==id
    if not same and wp:get_type_definition():get_full_name()~="app.cHunterWp05Handling" then return end
    local s=snapshot(name,id)
    if focus then
        s.focus=true
        local ok,v=pcall(focusData,pm,wp,s)
        if ok and v~=nil then
            s.open=v
        else
            local valid,timing=pcall(wp.get_field,wp,"_IsRequestJustTimingEffect")
            s.open=valid and timing==true
        end
        return s
    end

    if s.prep then
        local starting=not (same and run and run.song and prev.prep and prev.action==name)
        if starting then
            local ok,n=pcall(stockCount,wp,"get_MusicStockBuff")
            if ok then s.stock=n end
        end
        -- Beat 2 waits for the follow-up motion. No layer or queue polling
        -- is needed during contact. Only normal wind-ups learn directions.
        if name=="cMStart2" then return s end
        if name~="cMStart3" and (starting or not run.dir) then
            local ok,dir=pcall(actionDirection,action,td,name)
            if ok then s.dir=dir end
        end
        pcall(sampleMotion,hunter,s)
        return s
    end

    -- Once the last melody is anchored, only a change of action matters.
    if same and prev.song and run and run.anchor and
       (run.exhausted or run.index==3) then return s end
    pcall(sampleMotion,hunter,s)
    sampleQueues(wp,s)
    local ok,count=pcall(wp.call,wp,"get_MStartCount")
    if ok and finite(count) then s.count=count end
    return s
end

local profiles,historyCount={},0
local focusHistory={}

local function medianPush(t,n)
    t[3],t[2],t[1]=t[2],t[1],n
    if not t[3] then return n end
    return n+t[2]+t[3]-min(n,t[2],t[3])-max(n,t[2],t[3])
end
local function remember(tag,n)
    if not tag or n<0.10 or n>5 then return end
    local t=profiles[tag]
    if not t then
        if historyCount>=96 then return end
        t={}
        profiles[tag],historyCount=t,historyCount+1
    end
    t.target=medianPush(t,n)
    local value=ms(t.target)
    if cfg.frameHints[tag]~=value then
        cfg.frameHints[tag],dirtyAt=value,os.clock()
    end
end
-- Estimates in seconds from motion frame 0 to the beginning of MWait.
-- Bank 20. Recorded transitions include 304 -> 278 -> 262, 316 -> 263,
-- and 277 -> 261. The opening motions include variable time before the
-- attack. Read the late frames rather than replaying the whole wall time.
-- Motion paths are scoped by action and bank, not just by a motion ID.
-- Numeric entries are time from clip frame zero to the loop, in seconds.
local TO_LOOP={
    ["cMStart1/20/277/20/261"]=0.657,
    ["cMStart1FrontOnly/20/267/20/261"]=0.661,
    ["cMStart1/20/304/20/278/20/262"]=0.57136,
    ["cMStart1FrontOnly/20/304/20/278/20/262"]=0.573,
}
-- Drawing the horn can prepend a blend or skip straight to the last clip.
-- Only bank 20 ground starts share these offsets. Keep the full path and
-- direction for calibration even when the beginning was missed.
local GROUND_TO_LOOP={
    [261]=0.659, [262]=0.572, [263]=0.408,
    [275]=2.81647, [276]=2.81602, [278]=1.823, [316]=1.654,
}
local LEAD_IN=0.034
-- Performance Beat has separate WP05 motion families. The motion tracks
-- run through frames 70 and 106; 232/233/234/240 connect to 270 at 71.
local beats={cMStart2=2,cMStart3=3}
local beatFrames={[232]=71,[233]=71,[234]=71,[240]=71,
                  [237]=107,[238]=107,[239]=107,[241]=107}
local POST_HIT_LEAD=0.450
local ringBuffer={}
local function emptyRings()
    for i=#ringBuffer,1,-1 do ringBuffer[i]=nil end
    return ringBuffer
end
local function newSong(s,now)
    local stage=beats[s.action] or 1
    if s.song and (s.count==2 or s.count==3) then stage=s.count end
    local ordinal=stage
    if stage>1 and run and run.song and run.anchor then
        ordinal=min(3,max(stage,run.index+1))
    end
    run={startAction=s.action,song=true,start=now,band=makeBand(false,stage==2 and POST_HIT_LEAD or nil),
         stage=stage,index=ordinal,segments={}}
    run.drawStart=drawStarts[s.action] or (s.prep and s.action:find("FrontOnly$")~=nil)
    run.band.fromSheath=drawStarts[s.action]
    if s.prep and s.stock and s.stock>0 then run.initialStock=s.stock end
end

-- Entering cMWait is not a beat. The same bank 20
-- loop (270) is entered near frame 34.7, 71.7 or 0.7 depending on the
-- previous action. Use the recurring phase in that loop as the reference.
local LOOP_PHASE={[269]=34.7,[270]=34.7,[271]=38.7}
local function phaseFor(s)
    if s.bank==20 and (not s.last or math.abs(s.last-106)<0.51) then
        return LOOP_PHASE[s.mot]
    end
end

local function prepareBeat(b,s,now,lead)
    -- Stage 2 enters 270 *after* the target phase. Wait for the actual
    -- loop and track the wrap. Never signal at the end of the strike.
    if b.stage==2 then return false end
    -- Stage 3 enters at ~0.7; start the final encore's reference slightly
    -- before the transition to preserve the full lead and a zero radius.
    if not s.frame or s.bank~=20 or beatFrames[s.mot]~=107 then return false end
    local eta=(106.3-s.frame+34.0)/60
    if eta<=b.band.lead+LEAD_IN and eta>=b.band.lead-LEAD_IN then
        b.growAt=now+max(0,eta-b.band.lead)
        b.flight=b.growAt+b.band.lead
    end
    return eta<=lead
end

local function enterPhase(b,s,now)
    if b.stage~=2 and b.stage~=3 then return false end
    local phase=phaseFor(s)
    if not phase or not s.frame then
        -- If the first layer sample is unavailable or movement already
        -- replaced the stationary loop, retain a phase forecast instead
        -- of immediately flashing at the action transition.
        local delta=b.stage==2 and 69 or 34
        b.phase={frame=34.7,period=106,eta=now+delta/60,fallback=true}
        return true
    end
    local period=s.last or 106
    local delta=phase-s.frame
    if delta < -2 then delta=delta+period end
    if delta<3 then return false end
    b.phase={frame=phase,key=s.key,period=period,waitWrap=s.frame>phase+2,eta=now+delta/60}
    return true
end

local function trackPhase(b,s,old,now)
    local phase=b.phase
    if not phase then return end
    if phase.fallback and phaseFor(s) and s.frame and now-b.entered<0.20 then
        if enterPhase(b,s,now) then phase=b.phase end
    end
    if phase.key and s.key==phase.key and s.frame then
        if phase.waitWrap and s.frame<phase.frame then
            phase.waitWrap=false
        end
        -- Use fresh layer samples during approach. A switch to moving
        -- playback keeps the last prediction rather than restarting it.
        local left=phase.frame-s.frame+(phase.waitWrap and phase.period or 0)
        if math.abs(now+left/60-phase.eta)<0.25 then
            phase.eta=now+left/60
            if not phase.waitWrap and not phase.cross and left<=0 then
                phase.cross=phase.eta
            end
        end
    end
    if old and old.song and old.available==true and s.available==false then
        b.exhausted=true
    end
    local remaining=phase.eta-now
    if not b.flight and remaining<=b.band.lead+LEAD_IN then
        b.growAt=now+max(0,remaining-b.band.lead)
        b.flight=b.growAt+b.band.lead
    end
    if not b.anchor and (phase.cross or remaining<=1e-7) then
        b.anchor=phase.cross or phase.eta
    end
    return b.shown or remaining<=max(b.band.lead,TRAVEL-b.band.a)+LEAD_IN
end

local function trackSegment(b,s,now)
    if not s.key or not s.frame then return end
    local changedDir=not b.dir and s.dir
    if changedDir then b.dir=s.dir end
    local clip=b.segments[#b.segments]
    if not clip or clip.motion~=s.key or clip.frame>s.frame+2 then
        if #b.segments>=12 then return end
        if not clip or clip.action~=s.action then b.path=s.key
        else b.path=b.path.."/"..s.bank.."/"..s.mot end
        clip={motion=s.key,action=s.action,path=b.path,first=now}
        if s.bank==20 and (drawStarts[s.action] or s.action:find("^cMStart")) then
            clip.seed=TO_LOOP[b.path] or GROUND_TO_LOOP[s.mot]
            clip.terminal=s.mot==261 or s.mot==262 or s.mot==263
            if s.mot==267 or s.mot==268 then b.drawStart=true end
            -- Some variants use a different ID for the transition clip.
            -- Only use known tail lengths after an observed draw swing.
            if drawStarts[s.action] and not clip.seed and #b.segments>0 and now-b.start>.45
               and (s.last==39 or s.last==34 or s.last==24) then
                clip.seed,clip.terminal=(s.last+.5)/60,true
            end
        end
        b.segments[#b.segments+1]=clip
    end
    clip.frame,clip.at=s.frame,now
    if not clip.tag or changedDir then clip.tag=clip.path.."/"..(b.dir or "X") end
    return clip
end
local function learnSegments(b,s,now)
    -- A slow render tick can first see the draw several frames into the
    -- loop. Do not bake that delay into the next draw's calibration.
    local phase=drawStarts[b.startAction] and phaseFor(s)
    if phase and s.frame and s.frame>phase and s.frame<=phase+3 then
        now=now-(s.frame-phase)/60
    end
    for _,c in ipairs(b.segments) do
        -- Only use samples collected close to a real loop. Ignores long
        -- introductory swings, abandoned actions and single-frame blends.
        local remaining=now-c.at
        local estimate=c.frame/60+remaining
        local seed=c.seed
        if c.at-c.first>=0.045 and remaining>=0 and remaining<=SWING_LEAD
           and #c.tag<=96 and (not seed or math.abs(seed-estimate)<0.075) then
            remember(c.tag,estimate)
        end
    end
end
-- If the launch was missed, shorten only this melody's approach. Keep
-- the same pixels/second and the original input window without backdating.
local function lateSwing(b,now,remaining)
    b.normalBand=b.normalBand or b.band
    b.band=makeBand(false,remaining)
    b.band.fromSheath=b.normalBand.fromSheath
    b.growAt,b.flight=now,now+remaining
end
local function planSwing(b,s,clip,now)
    local lead=max(b.band.lead,TRAVEL-b.band.a)+LEAD_IN
    if beats[s.action] then return prepareBeat(b,s,now,lead) end
    if not clip or (not clip.terminal and now-b.start<0.075) then return false end
    -- Prioritize a calibration of the same recorded variant. Never reuse
    -- the total duration of a previous performance as a countdown.
    local key,path=clip.tag,clip.path
    local localHint=profiles[key] and profiles[key].target
    local saved=cfg.frameHints[key]
    local seed=clip.seed
    local offset=localHint or (saved and saved/1000)
    if not offset or (seed and math.abs(seed-offset)>0.075) then offset=seed end
    if not offset then
        -- Only show the stationary target until the late motion is observed.
        if path=="cMStart1/20/277" then return now-b.start>=2.936-lead end
        if path=="cMStart1FrontOnly/20/267" then return now-b.start>=1.964-lead end
        if path=="cMStart1FrontOnly/20/304" or path=="cMStart1/20/304" then
            return now-b.start>=2.212-lead
        end
        return false
    end
    local eta=offset-s.frame/60
    -- Schedule a frame ahead. Never backdate a launch: a late segment
    -- would otherwise reveal an already expanded circle on its first frame.
    if eta<=SWING_LEAD+LEAD_IN and eta>=SWING_LEAD-LEAD_IN then
        b.growAt=now+max(0,eta-SWING_LEAD)
        b.flight=b.growAt+SWING_LEAD
    elseif eta>0 and eta<SWING_LEAD and (clip.terminal or b.drawStart) then
        lateSwing(b,now,eta)
    end
    return eta<=lead
end

-- Continued recitals can stay inside the SAME cMWait/cMMove instance for
-- all three songs. Do not depend on exit/re-entry, a rising Just flag, or
-- the previous prompt having fired. Keep one independent clock per melody.
local function cadenceKey(s)
    return "cPhrase/"..tostring(s.bank or 0).."/"..tostring(s.mot or 0)
end
local function cadence(s)
    if phaseFor(s) and s.last then return s.last/60,"motion" end
    local key=cadenceKey(s)
    local learned=profiles[key] and profiles[key].target or
                  (cfg.frameHints[key] and cfg.frameHints[key]/1000)
    if learned and learned>=0.55 and learned<=3.50 then return learned,"learned" end
    if s.last and s.last>=32 and s.last<=209 then return (s.last+1)/60,"motion" end
    -- Bootstrap only. No per-song interval was present in the user logs.
    -- It is replaced by a measured cue interval when available.
    return 1.20,"estimate"
end
local function startQueue(b,s,now)
    local step,source=cadence(s)
    local limit=b.initialStock and min(3,b.index+b.initialStock-1) or 3
    if not b.initialStock then
        if s.stock==0 or (s.stock==nil and s.available==false) then limit=b.index
        elseif s.stock then limit=min(3,b.index+s.stock) end
    end
    if b.exhausted then limit=b.index end
    b.queue={key=cadenceKey(s),step=step,limit=limit,source=source,
        first=b.index,observed=b.index,marker=now,slots={}}
end
local function observeQueue(b,s,old,now)
    local q=b.queue
    if not old or not old.song then return end
    local since=now-q.marker
    if b.exhausted then return end
    if s.available==false and old.available==true and since<0.40 then
        q.limit=b.index
        b.exhausted=true
        return
    end
    local played=s.playedCount and old.playedCount and s.playedCount>old.playedCount
    local consumed=s.stock and old.stock and s.stock<old.stock
    local advance=s.count and old.count and s.count>old.count
    local rewind=s.frame and old.frame and s.key==old.key and s.frame+8<old.frame
    if rewind then
        -- A loop boundary need not be a note. Estimate the duration of a
        -- complete cycle, not the partial first cycle after a blend-in.
        if q.source=="estimate" and old.frame>=32 and old.frame<=209 then
            q.step=(old.frame+1)/60
            q.source="wrap"
        end
        if s.stock==nil and s.available~=false and not b.initialStock and q.observed<3 and since>=0.45 then
            q.limit=max(q.limit,q.observed+1)
        end
    end
    if not b.initialStock then
        if s.stock and s.stock>0 then
            q.limit=max(q.limit,min(3,q.observed+s.stock))
        elseif s.stock==nil and s.available==true then
            q.limit=max(q.limit,min(3,q.observed+1))
        end
    end
    if not (played or consumed or advance) or since<0.48 or q.observed>=3 then return end
    q.observed=q.observed+1
    q.limit=max(q.limit,q.observed)
    if consumed or played then
        if s.stock~=nil then q.limit=min(3,q.observed+s.stock) end
    end
    -- Adjacent count/queue updates frequently arrive one frame apart.
    -- A late observation is never used to move a circle already in flight.
    if since>=0.55 and since<=3.5 then
        q.step=since
        q.source="observed"
        remember(q.key,since)
    end
    q.marker=now
    local note=q.slots[q.observed]
    if not note then
        -- When the live counter advances without any prior queue data,
        -- indicate its window only. Never backdate a moving circle.
        q.slots[q.observed]={due=now,windowOnly=true}
    end
end
local function continuations(b,s,old,now,rings,lit)
    if not b.queue or b.queue.first==3 then return rings,lit end
    local q=b.queue
    observeQueue(b,s,old,now)
    local lead=max(b.band.lead,TRAVEL-b.band.a)+LEAD_IN
    for i=q.first+1,q.limit do
        local note=q.slots[i]
        if not note then
            local due=q.marker+(i-q.observed)*q.step
            local ready=due-lead
            if q.source=="estimate" and not b.initialStock and s.stock==nil and s.available~=true then
                ready=max(ready,q.marker+0.50)
            end
            if now>=ready then
                note={due=due}
                q.slots[i]=note
            end
        end
        if note and not note.finished then
            local age=now-note.due
            if age>b.band.z+1e-7 then
                note.finished=true
            else
                rings=rings or emptyRings()
                if not note.growAt and not note.windowOnly and now>=note.due-b.band.lead-LEAD_IN then
                    note.growAt=max(now,note.due-b.band.lead)
                    note.due=note.growAt+b.band.lead
                    age=now-note.due
                end
                if note.growAt and now>note.growAt+1e-8 then
                    rings[#rings+1]=(now-note.growAt)/TRAVEL
                end
                if age+1e-7>=b.band.a then
                    lit=true
                    if not note.fired then
                        note.fired=true
                        b.index=i
                    end
                end
            end
        end
    end
    return rings,lit
end

-- If only the very first loop sample was available, require a known
-- first-melody entry frame. Loading mid-loop must not invent a wind-up.
local function firstLoopEntry(s)
    if s.count~=1 or not s.last or not s.frame or s.bank~=20 then return false end
    if s.action=="cMMove" and s.mot==272 then return s.frame<=3 end
    local phase=phaseFor(s)
    return phase and math.abs(s.frame-phase)<=3
end
local function encore(s,old,now)
    if not run or not run.song or (s.prep and run.entered) or
       (drawStarts[s.action] and not drawStarts[run.startAction]) or
       (beats[s.action] and old and old.action~=s.action and run.startAction~=s.action) then
        newSong(s,now)
    end
    local b=run
    if s.prep then
        local clip
        if b.stage==1 then clip=trackSegment(b,s,now) end
        if not b.flight then
            local visible=planSwing(b,s,clip,now)
            if not (visible or b.shown or b.flight) then return end
            if not b.flight then return emptyRings(),false end
        end
    elseif s.song then
        if not b.entered then
            -- At a handoff, the layer can still contain the outgoing attack
            -- for a render tick. Do not treat that residual clip as a loop.
            if b.stage>1 and s.bank==20 and beatFrames[s.mot] then return end
            b.entered=now
            if not enterPhase(b,s,now) then
                b.anchor=now
                if b.stage==1 and not b.flight and
                   ((b.drawStart and old and old.prep) or firstLoopEntry(s)) then
                    b.band.fromSheath=true
                    lateSwing(b,now,0)
                end
                b.flight=b.flight or now
                if old and old.prep and b.stage==1 then learnSegments(b,s,now) end
            end
        end
        if b.phase and not b.anchor then
            local visible=trackPhase(b,s,old,now)
            if not visible then return end
            if not b.flight then return emptyRings(),false end
        end
        if b.anchor and not b.queue then startQueue(b,s,b.anchor) end
    else return end

    -- A render gap can straddle a scheduled launch. Show the center on
    -- the first successful paint, then never rewind a visible circle.
    if b.stage==1 and b.growAt and not b.growthShown and
       (b.restarting or now-b.growAt>LEAD_IN) and (now<b.flight or now==b.entered) then
        lateSwing(b,now,max(0,b.flight-now))
        b.restarting=true
    end
    -- One fixed growth rate. Only a real handoff to the relevant melody
    -- can arm the band's highlight. Never count the tail of the preceding
    -- strike as an additional melody.
    local age=now-(b.phase and b.anchor or b.flight)
    local active=b.anchor~=nil and age+1e-7>=b.band.a and age<=b.band.z+1e-7
    if age>b.band.z+1e-7 and (not b.phase or b.anchor) then
        if b.normalBand then b.band,b.normalBand=b.normalBand,nil end
        return continuations(b,s,old,now,nil,false)
    end
    local rings=emptyRings()
    if b.growAt and now>b.growAt+1e-8 then
        local p=(now-b.growAt)/TRAVEL
        if p<=b.band.outer+1e-7 then rings[1]=p end
    end
    return continuations(b,s,old,now,rings,active)
end

-- Each complete measured sequence provides five absolute times. Ignore
-- interrupted sequences and missing notes. Never train on a success flag.
local function learnPattern(t)
    if not validPattern(t) then return end
    local candidate={}
    for i,v in ipairs(t) do
        focusHistory[i]=focusHistory[i] or {}
        candidate[i]=medianPush(focusHistory[i],v)
    end
    if not validPattern(candidate) then return end
    for i,v in ipairs(candidate) do
        if v~=cfg.focusMarks[i] then
            cfg.focusMarks=candidate
            dirtyAt=os.clock()
            return
        end
    end
end
local function prepareNotes(q,n,step)
    q.deadlines={}
    for i=1,n do
        local entry=cfg.focusMarks[i]
        if entry then q.deadlines[i]=q.start+(entry+cfg.focusShiftMs)/1000
        else q.deadlines[i]=q.deadlines[i-1]+step end
    end
end
-- Every note has its own fixed flight. No clamping at 100%, no held
-- position on a tempo change, and no global clock reset on the first hit.
local function noteRings(q,now,previewing)
    local rings=emptyRings()
    local hot=false
    for id=1,q.notes do
        local remaining=q.deadlines[id]-now
        if remaining>=TRAVEL-1e-8 then break end
        -- Do not remove a note when it passes the inner rim. Let it
        -- traverse the complete band, independently of the next note.
        if remaining>=-q.band.z-1e-7 then
            rings[#rings+1]=1-remaining/TRAVEL
            if -remaining+1e-7>=q.band.a and
               (previewing or q.actual[id] or q.band.a<0) then hot=true end
        end
    end
    return rings,hot
end
local function focus(s,old,now)
    if not run or not run.focus then
        run={focus=true,start=now,played=0,actual={},band=makeBand(true),
             step=s.step or 0.375,notes=s.notes or #SEED}
        prepareNotes(run,run.notes,run.step)
    end
    local q=run
    local rise=s.open and (not old or not old.open)
    local debounce=max(0.110,min(0.240,q.step*0.60))
    if rise and q.played<q.notes and (not q.hit or now-q.hit>debounce) then
        if q.hit then q.step=now-q.hit end
        q.played=q.played+1
        q.hit=now
        q.actual[q.played]=ms(now-q.start)
        if q.played==q.notes then learnPattern(q.actual) end
    end
    if now>q.deadlines[q.notes]+q.band.z+1e-7 then return end
    return noteRings(q,now,false)
end
local function update(s,now)
    if not prev or prev.id~=s.id or prev.focus~=s.focus then reset() end
    local old=prev
    prev=s
    if s.focus then return focus(s,old,now) end
    return encore(s,old,now)
end

-- The center is resolution-independent. Radius is 48 px at 1080p / 100%.
local function layout(band)
    local size = imgui.get_display_size()
    local w,h = size.x,size.y
    if w < 100 or h < 80 then return end
    local unit = max(0.75, min(w/1920,h/1080))
    local ext = band and band.outer or 1
    local base = min(48*unit, (min(w,h)-12*unit)/(6*ext))
    local r = base*cfg.scale/100
    local pad = r*ext+5*unit
    local x = clamp(w*cfg.x/100,pad,w-pad)
    local y = clamp(h*cfg.y/100,pad,h-pad)
    return x,y,r,unit,w,h,base
end
local function color(rgb, alpha)
    return rgb + floor(alpha*cfg.opacity/100+0.5)*16777216
end
-- One output buffer, consumed synchronously before the next render.
local center={0,0}
local white,mint,ink=0xFFFDF9,0xD0FF53,0x1B120B
local function stroke(list,u,radius,rgb,weight,alpha)
    if radius<=0 then return end
    local sides=clamp(floor(radius*1.4+0.5),24,180)
    local thickness=min(weight,radius)
    local edge,fill=color(ink,180),color(rgb,alpha or 255)
    if list then
        list:add_circle(center,radius,edge,sides,min(radius,thickness+1.8*u))
        list:add_circle(center,radius,fill,sides,thickness)
    else
        local n=floor(max(0,thickness-1)/2+0.5)
        for i=-n-1,n+1 do
            if radius+i>0 then
                draw.outline_circle(center[1],center[2],radius+i,math.abs(i)>n and edge or fill,sides)
            end
        end
    end
end
local function drawCue(rings,lit,band)
    local x,y,r,u=layout(band)
    if not x then return false end
    center[1],center[2]=x,y
    local list=imgui.get_background_draw_list and imgui.get_background_draw_list()
    if list and not list.add_circle then list=nil end
    local width=max(1.5,min(2.4*u,r*0.09))
    local a,z=r*band.inner,r*band.outer
    local thin=max(0.9,min(1.6*u,(z-a)*0.25))
    if list and z-a>1 then
        -- A full-size mint annulus must not precede the approaching circle.
        local tint=band.fromSheath and not lit and white or mint
        list:add_circle(center,(a+z)/2,color(tint,lit and 98 or 22),clamp(floor(z*1.4+0.5),24,180),z-a)
    end
    stroke(list,u,a,white,thin)
    stroke(list,u,z,white,thin)
    for i=1,#rings do
        local p=rings[i]
        local active=lit and p>=band.inner-1e-6 and p<=band.outer+1e-6
        stroke(list,u,r*p,mint,active and width*1.35 or width,max(125,255-50*(i-1)))
    end
    return true
end

local function paint(rings,lit,band)
    local ok,drawn=pcall(drawCue,rings,lit,band)
    return ok and drawn
end
local previewFocus,previewBeat=false,false
local function previewBand()
    return makeBand(previewFocus,previewBeat and POST_HIT_LEAD or nil)
end
local function stopPreview() previewAt,drag=nil,nil end
local retryAt=0
local function frame()
    if not cfg.enabled and not dirtyAt and not previewAt then return end
    local now=os.clock()
    if dirtyAt and now-dirtyAt>=0.6 and not run then save() end
    if previewAt and not reframework:is_drawing_ui() then stopPreview() end
    if not cfg.enabled or now<retryAt then return end
    local ok,s,delay,windup=pcall(readGame)
    if not ok then
        reset()
        retryAt=now+0.5
        return
    end
    if not s then
        if run or prev then reset() end
        if windup then stopPreview() end
        if delay and delay>0 then retryAt=now+delay end
        return
    end
    if previewAt then stopPreview() end
    local progress,lit=update(s,now)
    if progress and run and paint(progress,lit,run.band) then
        run.shown=true
        if progress[1] or run.restarting then run.growthShown=true end
    end
end
re.on_frame(frame)

-- Direct manipulation exists only inside the open preview panel. No input
-- callbacks, cursor grabs or invisible ImGui windows during gameplay.
local function adjust(now)
    local band=previewBand()
    local x,y,r,u,w,h = layout(band)
    if not x or not (imgui.get_mouse and imgui.is_mouse_clicked and imgui.is_mouse_down) then return end
    local m = imgui.get_mouse()
    if not finite(m.x) or not finite(m.y) then drag=nil return end
    local dx,dy = m.x-x,m.y-y
    local distance = math.sqrt(dx*dx+dy*dy)
    if imgui.is_mouse_clicked(0) then
        local p,sz = imgui.get_window_pos(),imgui.get_window_size()
        local inMenu = m.x >= p.x and m.x <= p.x+sz.x and m.y >= p.y and m.y <= p.y+sz.y
        local edge=band.outer*r
        local tolerance=min(edge*0.33,max(7,8*u))
        if not inMenu and distance<=edge+tolerance then
            drag={dx=dx,dy=dy,x=x,y=y}
            local d1,d2=math.abs(distance-band.inner*r),math.abs(distance-edge)
            if min(d1,d2)<=tolerance then
                drag.key=band.kind..(d1<d2 and "StartMs" or "EndMs")
                drag.at,drag.initial,drag.r=distance,cfg[drag.key],r
            end
        end
    end
    if not imgui.is_mouse_down(0) then drag=nil end
    if not drag then return end
    if drag.key then
        local delta=math.sqrt((m.x-drag.x)^2+(m.y-drag.y)^2)-drag.at
        local value=drag.initial+delta*1000*TRAVEL/drag.r
        local lo,hi=limits(drag.key)
        cfg[drag.key]=clamp(floor(value+0.5),lo,hi)
    else
        local pad = band.outer*r+5*u
        cfg.x = 100*clamp(m.x-drag.dx,pad,w-pad)/w
        cfg.y = 100*clamp(m.y-drag.dy,pad,h-pad)/h
    end
    dirtyAt = now
end
local function preview(now)
    adjust(now)
    if previewFocus then
        local q={start=0,notes=#SEED,band=makeBand(true)}
        prepareNotes(q,q.notes,0.375)
        local t=(now-previewAt)%(q.deadlines[q.notes]+q.band.z+0.28)
        local rings,lit=noteRings(q,t,true)
        paint(rings,lit,q.band)
    else
        local band=previewBand()
        local wait=LEAD_IN+max(0,TRAVEL-band.a-band.lead)
        local t=(now-previewAt)%(wait+band.lead+band.z+0.28)-wait
        local active=t>=band.lead+band.a and t<=band.lead+band.z
        paint(t>=0 and t<=band.lead+band.z and {t/TRAVEL} or {},active,band)
    end
end

local function control(k,label)
    local changed,v
    if k=="x" or k=="y" then
        changed,v = imgui.slider_float(label,cfg[k],0,100,"%.1f")
    elseif ranges[k] then
        local lo,hi=limits(k)
        changed,v = imgui.slider_int(label,cfg[k],lo,hi,"%d")
    else
        changed,v = imgui.checkbox(label,cfg[k])
    end
    if changed then
        if ranges[k] then v=clamp(v,limits(k)) end
        cfg[k],dirtyAt = v,os.clock()
        if k=="enabled" then reset() retryAt=0 stopPreview() end
    end
end
local function menu()
    local title=tr("狩猎笛完美演奏视觉辅助","Hunting Horn Perfect Performance Visual Aid")
    if not imgui.tree_node(title.."  1.7.2###HornCueMain") then stopPreview() return end
    control("chinese",tr("中文","Chinese").."###HornCueLanguage")
    imgui.same_line()
    control("enabled",tr("启用圆环","Enable rings"))
    imgui.same_line()
    if imgui.button(tr("恢复默认","Defaults")) then
        cfg,dirtyAt=settings(),os.clock()
        focusHistory,profiles,historyCount={},{},0
        stopPreview()
    end
    imgui.text(tr("预览","Preview"))
    imgui.same_line()
    if imgui.button(tr("迭加","Encore")) then
        previewAt,previewFocus,previewBeat=os.clock(),false,false
    end
    imgui.same_line()
    if imgui.button(tr("第二次奏击","Beat 2")) then
        previewAt,previewFocus,previewBeat=os.clock(),false,true
    end
    imgui.same_line()
    if imgui.button(tr("集中音击","Focus Strike")) then
        previewAt,previewFocus,previewBeat=os.clock(),true,false
    end
    if previewAt then
        if imgui.button(tr("结束调整","Done")) then stopPreview() end
        imgui.same_line()
        imgui.text(tr("拖圆心移动，拖白圈调时间。","Drag center to move or rims to adjust timing."))
    end
    if imgui.tree_node(tr("位置与大小","Layout").."###HornCueLayout") then
        control("x",tr("水平位置 (%)","Horizontal (%)"))
        control("y",tr("垂直位置 (%)","Vertical (%)"))
        control("scale",tr("大小 (%)","Size (%)"))
        control("opacity",tr("不透明度 (%)","Opacity (%)"))
        imgui.tree_pop()
    end
    if imgui.tree_node(tr("普通演奏与奏击","Encore and beats").."###HornCueEncore") then
        control("encoreStartMs",tr("内圈 (ms)","Inner (ms)").."###EncoreStart")
        control("encoreEndMs",tr("外圈 (ms)","Outer (ms)").."###EncoreEnd")
        imgui.tree_pop()
    end
    if imgui.tree_node(tr("集中音击","Focus Strike").."###HornCueFocus") then
        control("focus",tr("启用音符提示","Show note cues"))
        control("focusStartMs",tr("内圈 (ms)","Inner (ms)").."###FocusStart")
        control("focusEndMs",tr("外圈 (ms)","Outer (ms)").."###FocusEnd")
        control("focusShiftMs",tr("扩圈微调 (ms)","Approach shift (ms)"))
        imgui.tree_pop()
    end
    if saveError then
        imgui.text(tr("设置保存失败。","Settings could not be saved."))
        if imgui.button(tr("重试保存","Retry save")) then dirtyAt=os.clock() save() end
    end
    if previewAt then preview(os.clock()) end
    imgui.tree_pop()
end
re.on_draw_ui(menu)
