local camera = require('openmw.camera')
local core = require('openmw.core')
local I = require('openmw.interfaces')
local input = require('openmw.input')
local self = require('openmw.self')
local storage = require('openmw.storage')
local types = require('openmw.types')
local util = require('openmw.util')
local ambient = require('openmw.ambient')

local secGen = storage.playerSection('SettingsBodyWeakpointsGeneral')
local secDef = storage.playerSection('SettingsArrowDeflect')
local timer, wasAtk = 0.0, false
local SKILLS = {
    [types.Weapon.TYPE.ShortBladeOneHand] = 'shortblade', [types.Weapon.TYPE.LongBladeOneHand] = 'longblade',
    [types.Weapon.TYPE.LongBladeTwoHand] = 'longblade', [types.Weapon.TYPE.BluntOneHand] = 'bluntweapon',
    [types.Weapon.TYPE.BluntTwoClose] = 'bluntweapon', [types.Weapon.TYPE.BluntTwoWide] = 'bluntweapon',
    [types.Weapon.TYPE.SpearTwoWide] = 'spear', [types.Weapon.TYPE.AxeOneHand] = 'axe', [types.Weapon.TYPE.AxeTwoHand] = 'axe',
}

local function meleeState()
    if types.Actor.getStance(self) ~= types.Actor.STANCE.Weapon then return false, false, nil end
    local r = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedRight)
    if not r or not r:isValid() then return true, true, 'handtohand' end
    if not types.Weapon.objectIsInstance(r) then return false, false, nil end
    local rec = types.Weapon.record(r)
    local sk = rec and SKILLS[rec.type]
    return sk ~= nil, false, sk
end

local M = {}
function M.update(dt)
    if secGen:get('masterModEnabled') == false or secDef:get('enabled') == false then timer = 0; return end
    local ok, unarmed = meleeState()
    local pressed = input.isActionPressed(input.ACTION.Use)
    if ok and ((wasAtk and not pressed) or (unarmed and pressed and not wasAtk)) then
        timer = secDef:get('deflectWindow') or 0.25
    end
    wasAtk = pressed
    if timer > 0 then timer = math.max(0.0, timer - math.max(0, dt or 0)) end
end

function M.tryDeflect(attack, showMsg, rumble)
    if not attack or timer <= 0 or secGen:get('masterModEnabled') == false or secDef:get('enabled') == false then return false end
    local isRanged = (attack.sourceType == I.Combat.ATTACK_SOURCE_TYPES.Ranged) or (attack.ammo ~= nil)
    if not isRanged and attack.weapon and attack.weapon:isValid() and types.Weapon.objectIsInstance(attack.weapon) then
        local wt = types.Weapon.record(attack.weapon).type
        isRanged = (wt == types.Weapon.TYPE.MarksmanBow or wt == types.Weapon.TYPE.MarksmanCrossbow or wt == types.Weapon.TYPE.MarksmanThrown)
    end
    local ok, unarmed, sk = meleeState()
    if not isRanged or not ok then return false end

    local yaw, pitch = self.rotation:getYaw(), camera.getPitch()
    local fwd = util.vector3(math.sin(yaw)*math.cos(pitch), math.cos(yaw)*math.cos(pitch), -math.sin(pitch)):normalize()
    if attack.attacker and attack.attacker:isValid() then
        local d = attack.attacker.position - self.position
        if d:length2() > 1.0 and fwd:dot(d:normalize()) < 0.68 then return false end
    end

    local fat = types.Actor.stats.dynamic.fatigue(self)
    local cost = secDef:get('fatigueCost') or 5
    if fat and cost > 0 then fat.current = math.max(0, fat.current - cost) end

    if secDef:get('useSkillRoll') ~= false then
        local sv = (types.NPC.objectIsInstance(self) and sk and types.NPC.stats.skills[sk] and types.NPC.stats.skills[sk](self).modified) or 30
        local av = types.Actor.stats.attributes.agility(self).modified or 30
        local fr = (fat and fat.base > 0) and math.max(0, math.min(1, fat.current / fat.base)) or 1
        local ch = math.max(8, math.min(95, ((sv * 0.6) + (av * 0.4)) * (0.75 + 0.5 * fr)))
        if (math.random() * 100) > ch then
            pcall(ambient.playSound, 'Item Weapon Longblade Down', { volume = 0.65, pitch = 1.45 })
            return false
        end
    end

    local hDmg, fDmg = (attack.damage and attack.damage.health) or 0, (attack.damage and attack.damage.fatigue) or 0
    local isThrown = attack.weapon and attack.weapon:isValid() and types.Weapon.objectIsInstance(attack.weapon) and (types.Weapon.record(attack.weapon).type == types.Weapon.TYPE.MarksmanThrown)
    local ammoId = nil
    if type(attack.ammo) == 'string' then ammoId = attack.ammo elseif attack.ammo ~= nil then local okA, idA = pcall(function() return attack.ammo.recordId end); if okA and idA then ammoId = idA end end
    local recId = ammoId or (isThrown and attack.weapon.recordId or nil)
    if unarmed and secDef:get('catchUnarmed') ~= false then
        attack.successful = false
        if attack.damage then attack.damage.health, attack.damage.fatigue, attack.damage.magicka = 0, 0, 0 end
        if recId then core.sendGlobalEvent('BD_CatchProjectile', { player = self.object, recordId = recId }) end
        pcall(ambient.playSound, 'Item Misc Up', { volume = 1.0, pitch = 1.15 })
        if rumble then rumble(0.45, 0.55, 80) end
        if showMsg then showMsg('Caught projectile!') end
        return true
    end

    core.sendGlobalEvent('PM_KineticFX', { pos = self.position + util.vector3(0,0,96) + (fwd*65), fxType = 'clash', sparks = true, hitstop = false })
    if rumble then rumble(0.65, 0.75, 95) end
    pcall(function() camera.setPitch(camera.getPitch() - 0.022) end)
    local shrap = secDef:get('shrapnelChance')
    if shrap == nil then shrap = 20 end
    if shrap > 0 and hDmg > 0 and (math.random() * 100) <= shrap then
        attack.successful = true
        if attack.damage then attack.damage.health, attack.damage.fatigue, attack.damage.magicka = math.max(1, hDmg * 0.5), fDmg * 0.5, 0 end
        pcall(ambient.playSound, 'Light Armor Hit', { volume = 0.95, pitch = 1.25 })
        if showMsg then showMsg('Deflected! Splintered shrapnel grazed you!') end
        return false
    end
    attack.successful = false
    if attack.damage then attack.damage.health, attack.damage.fatigue, attack.damage.magicka = 0, 0, 0 end
    if showMsg then showMsg('Deflected projectile!') end
    return true
end
return M
