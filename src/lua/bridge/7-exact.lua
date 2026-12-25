-- Bridge. Exact recheck of a plan, and the search for the best combination of items, gems and passives.
-- Simulations ask PoB's calculator, which is fast. A recheck makes the change for real, saves the build, opens that save
-- from nothing and reads what PoB shows: what the player would see. The build is put back in the same way.
do
local LISTS = { "allocate", "deallocate", "equip", "unequip", "gems" }
local FLOORS = { "Life", "EnergyShield", "TotalEHP" }

local function reopen(xml, name)
	loadBuildFromXML(xml, name)
	if not build.spec then error("PoB could not open the build again", 0) end
	buildName = name
	Quest.restore()
	recalc()
end

-- PoB's calculator on one scenario, as pob_what_if computes it
local function simulate(sc, full)
	return (withTree(sc, function()
		local o = override(sc)
		local equips = o.equips
		o.equips = nil
		return withTemp(sc.config, sc.gems, function()
			local function run() return miscCalc()(o, full) end
			return equips and withEquips(equips, run) or run()
		end)
	end))
end

-- fn(outputs) with the scenario made for real in a build saved and opened again
local function forReal(sc, fn)
	local xml, name = M.export().xml, buildName
	local ok, res = pcall(function()
		M.apply({ config = sc.config, gems = sc.gems, tree_plan = sc.tree_plan, equip = sc.equip, allocate = sc.allocate, weapon_set = sc.weapon_set,
			deallocate = sc.deallocate, switch_attributes = sc.switch_attributes })
		for _, slot in ipairs(sc.unequip or {}) do
			local slots = build.itemsTab.slots
			local s = slots[slot] or slots[slot .. " 1"]
			if not s then error("Unknown slot '" .. tostring(slot) .. "' (pob_get_items names them)", 0) end
			s:SetSelItemId(0)
		end
		if sc.unequip then build.itemsTab:PopulateSlots() end
		recalc()
		reopen(M.export().xml, name)
		return fn(build.calcsTab.mainOutput)
	end)
	reopen(xml, name)
	if not ok then error(res, 0) end
	return res
end

-- Key stats and constraints a full PoB calculation gives, next to what the simulation said
local function recheck(sc, simulated, c)
	return forReal(sc, function(out)
		local real, sim, off = key(out), key(simulated), {}
		for k, v in pairs(real) do
			local s = sim[k]
			if k ~= "ManaNetPerSecond" and type(s) == "number" and type(v) == "number" and math.abs(s - v) > 0.011 + 1e-6 * math.abs(v) and not (k == "FullDPS" and s == 0) then
				off[#off + 1] = { stat = k, simulated = s, real = v, off_pct = v ~= 0 and num((s - v) / math.abs(v) * 100) or nil }
			end
		end
		table.sort(off, function(x, y) return x.stat < y.stat end)
		local all = {}
		for k, v in pairs(out) do if type(v) == "number" then all[k] = v end end
		return { real = real, all = all, differs = #off > 0 and off or nil, violations = violations(out, c or {}) }
	end)
end

function M.verify(a)
	needBuild()
	local sc = a.scenario or error("Give a scenario", 0)
	local before = key(build.calcsTab.mainOutput)
	local full = (build.calcsTab.mainOutput.FullDPS or 0) > 0
	local r = recheck(sc, simulate(sc, full), a.constraints)
	return { matches_simulation = r.differs == nil, differs = r.differs, changes = deltas(before, r.real), key_stats = r.real, violations = #r.violations > 0 and r.violations or nil,
		note = "The scenario was made for real in PoB, saved, opened again and computed in full; then the build was put back. changes and key_stats are that full calculation: quote them. differs lists the stats where the fast simulation of the other tools was off." }
end

-- One scenario out of several options
local function merge(options, picked, config)
	local sc = { config = config }
	for _, i in ipairs(picked) do
		local o = options[i].change
		for _, k in ipairs(LISTS) do
			for _, v in ipairs(o[k] or {}) do sc[k] = sc[k] or {}; sc[k][#sc[k] + 1] = v end
		end
		for id, at in pairs(o.switch_attributes or {}) do sc.switch_attributes = sc.switch_attributes or {}; sc.switch_attributes[id] = at end
	end
	return sc
end

-- What an option takes up: two options that take the same thing cannot go together
local function claims(o)
	local t = {}
	if o.exclusive then t["choice " .. o.exclusive] = true end
	for _, e in ipairs(o.change.equip or {}) do t["slot " .. e.slot] = true end
	for _, s in ipairs(o.change.unequip or {}) do t["slot " .. s] = true end
	for _, g in ipairs(o.change.gems or {}) do
		local at = "group " .. g.group .. " "
		for _, k in ipairs({ "replace", "remove", "gem" }) do if g[k] then t[at .. g[k]:lower()] = true end end
		for _, k in ipairs({ "with", "add" }) do if g[k] then t["new gem " .. g[k]:lower()] = true end end
	end
	return t
end

function M.plan_upgrades(a)
	needBuild()
	local t0, budget = os.clock(), a.time_budget_s or 45
	local cfg = gearConfig(a)
	local config = hasKeys(cfg) and cfg or nil
	local c = a.constraints or {}
	local tolerance = (a.defence_tolerance_pct or 0) / 100
	local maxChanges, limit = a.max_changes or 4, a.limit or 3

	-- The options: the caller's, then supports and passives PoB ranks best one by one
	local options, notes = {}, {}
	local function addOption(o)
		o.claims = claims(o)
		o.price = o.price or 0
		options[#options + 1] = o
	end
	for i, o in ipairs(a.options or {}) do
		local ch = {}
		for _, k in ipairs(LISTS) do if o[k] and #o[k] > 0 then ch[k] = o[k] end end
		if hasKeys(o.switch_attributes) then ch.switch_attributes = o.switch_attributes end
		if not next(ch) then error("Option " .. i .. " changes nothing: give it items, gems or passives", 0) end
		local names = {}
		if ch.equip then
			local list = {}
			for j, e in ipairs(ch.equip) do
				local item = itemFrom(e)
				names[#names + 1] = item.name
				list[j] = { item_text = e.item_text, unique = e.unique, slot = itemSlot(item, e.slot) }
			end
			ch.equip = list
		end
		addOption({ label = o.label or (#names > 0 and table.concat(names, " + ")) or ("option " .. i), change = ch, price = o.price, exclusive = o.exclusive })
	end
	local mainOut = build.calcsTab.mainOutput
	local objective = a.objective or ((mainOut.FullDPS or 0) > 0 and "FullDPS" or "CombinedDPS")
	if a.supports then
		local gi = build.mainSocketGroup
		local s = M.suggest_gems({ group = gi, metric = objective, config = cfg, limit = a.supports, exclude_lineage = a.exclude_lineage, time_budget_s = 20 })
		for _, r in ipairs(s.results) do
			for _, cur in ipairs(s.current_supports) do
				addOption({ label = r.name .. " instead of " .. cur.name, change = { gems = { { group = gi, replace = cur.name, with = r.name } } }, support = cur.measured_little and cur.name or nil })
			end
		end
	end
	local budgetPoints = pointBudget()
	local points = math.max(0, budgetPoints.unspent) + (a.extra_points or 0)
	if a.passives then
		if points < 1 then notes[#notes + 1] = "No passive point to spend: give extra_points, or free some with pob_optimize_tree first."
		else
			local s = M.suggest_nodes({ metric = objective, config = cfg, max_cost = math.min(10, points), limit = a.passives })
			for _, r in ipairs(s.results) do addOption({ label = "passive " .. r.name .. " (" .. r.id .. ")", change = { allocate = { r.id } } }) end
		end
	end
	if #options == 0 then error("Nothing to combine: give options, supports or passives", 0) end
	if #options > 120 then error(#options .. " options: at most 120. Give fewer, or lower supports", 0) end

	local full = objective == "FullDPS"
	local base = simulate({ config = config }, full)
	checkObjective(objective, base, "objective")
	local b0 = base[objective]
	if type(b0) ~= "number" then error("Unknown objective '" .. objective .. "'", 0) end
	local already = {}
	for _, v in ipairs(violations(base, c)) do already[v.stat] = v.value or 0 end
	-- What a result breaks that was not broken before, and the defences it loses
	local function broken(out, from, was)
		local list = {}
		for _, v in ipairs(violations(out, c)) do if not was[v.stat] or (v.value or 0) < was[v.stat] - 1e-6 then list[#list + 1] = v.text end end
		for _, k in ipairs(FLOORS) do
			local x, y = tonumber(from[k]) or 0, tonumber(out[k]) or 0
			if y < x * (1 - tolerance) - 0.5 then list[#list + 1] = string.format("%s drops from %.0f to %.0f", k, x, y) end
		end
		return list
	end
	local function gainOf(out, from) return from ~= 0 and num((out - from) / math.abs(from) * 100) or nil end

	local tried, evaluated, failed, outOfTime = {}, 0, {}, false
	local function evaluate(picked)
		local id = table.concat(picked, ",")
		if tried[id] ~= nil then return nil end
		tried[id] = true
		if os.clock() - t0 > budget then outOfTime = true; return nil end
		local price, seen = 0, {}
		for _, i in ipairs(picked) do
			price = price + options[i].price
			for k in pairs(options[i].claims) do if seen[k] then return nil end; seen[k] = true end
		end
		if a.budget and price > a.budget + 1e-9 then return nil end
		local used, freed = 0, 0
		local ok, out = pcall(function()
			local sc = merge(options, picked, config)
			local r, added, removed = withTree(sc, function()
				local rest = {}
				for k, v in pairs(sc) do if k ~= "allocate" and k ~= "switch_attributes" then rest[k] = v end end
				for k in pairs(sc.deallocate and override({ deallocate = sc.deallocate }).removeNodes or {}) do if type(k) == "table" and not k.ascendancyName then freed = freed + 1 end end
				return simulate(rest, full)
			end)
			used = added - removed - freed
			return r
		end)
		evaluated = evaluated + 1
		if not ok then if #picked == 1 then failed[#failed + 1] = { label = options[picked[1]].label, error = tostring(out) } end; return nil end
		if used > points and used > 0 then return nil end
		local list = broken(out, base, already)
		return { picked = picked, out = out, value = out[objective], price = price, points = used, ok = #list == 0, broken = list }
	end
	local function with(state, i)
		local p = {}
		for _, x in ipairs(state.picked) do if x == i then return nil end; p[#p + 1] = x end
		p[#p + 1] = i
		table.sort(p)
		return p
	end
	-- Alone, then in pairs (all of them while time allows: two changes can be good only together), then from the best ones up
	local good, level = {}, {}
	local function keep(r, into)
		if not r then return end
		into[#into + 1] = r
		if r.ok and r.value > b0 then good[#good + 1] = r end
	end
	local function best(list, n)
		table.sort(list, function(x, y) if x.value ~= y.value then return x.value > y.value end; return table.concat(x.picked, ",") < table.concat(y.picked, ",") end)
		local out, valid, other = {}, 0, 0
		-- Half the places go to combinations that keep the constraints, half to stronger ones another change could still repair
		for _, r in ipairs(list) do
			if r.ok and valid < n then valid = valid + 1; out[#out + 1] = r elseif not r.ok and other < n then other = other + 1; out[#out + 1] = r end
		end
		return out
	end
	for i = 1, #options do keep(evaluate({ i }), level) end
	local alone = {}
	for _, r in ipairs(level) do alone[r.picked[1]] = r end
	local usable = {}
	for i = 1, #options do if alone[i] then usable[#usable + 1] = i end end
	local allPairs = maxChanges >= 2
	if maxChanges >= 2 then
		local nextLevel = {}
		table.sort(usable, function(x, y) return alone[x].value > alone[y].value end)
		-- Strongest pairs first, so a search cut short has looked at the likely ones
		for sum = 3, 2 * #usable - 1 do
			for x = math.max(1, sum - #usable), math.floor((sum - 1) / 2) do
				local p = { usable[x], usable[sum - x] }
				table.sort(p)
				-- A third of the time stays for longer combinations
				if maxChanges > 2 and os.clock() - t0 > budget * 0.65 then allPairs = false; break end
				keep(evaluate(p), nextLevel)
			end
			if outOfTime or not allPairs then allPairs = false; break end
		end
		level = nextLevel
	end
	for _ = 3, maxChanges do
		if outOfTime or #level == 0 then break end
		local nextLevel = {}
		for _, state in ipairs(best(level, 8)) do
			for _, i in ipairs(usable) do local p = with(state, i); if p then keep(evaluate(p), nextLevel) end end
		end
		level = nextLevel
	end

	-- The best ones, without a passenger: a change that adds nothing to its combination is left out
	local step = math.max(1e-6 * math.abs(b0), 1e-9)
	for _, r in ipairs(good) do r.rank = math.floor(r.value / step + 0.5) end
	table.sort(good, function(x, y)
		if x.rank ~= y.rank then return x.rank > y.rank end
		if x.price ~= y.price then return x.price < y.price end
		if x.points ~= y.points then return x.points < y.points end
		if #x.picked ~= #y.picked then return #x.picked < #y.picked end
		return table.concat(x.picked, ",") < table.concat(y.picked, ",")
	end)
	local value = {}
	for _, r in ipairs(good) do value[table.concat(r.picked, ",")] = r.value end
	local finalists = {}
	for _, r in ipairs(good) do
		if #finalists >= limit + 2 then break end
		local passenger = false
		for k = 1, #r.picked > 1 and #r.picked or 0 do
			local p = {}
			for j, x in ipairs(r.picked) do if j ~= k then p[#p + 1] = x end end
			local v = value[table.concat(p, ",")]
			if v and v >= r.value - 1e-4 * math.abs(b0) then passenger = true; break end
		end
		-- Nor one that another matches for no more currency and points
		for _, f in ipairs(finalists) do if f.rank == r.rank and f.price <= r.price and f.points <= r.points then passenger = true; break end end
		if not passenger then finalists[#finalists + 1] = r end
	end

	-- Each finalist computed in full, on its own save; the order and the numbers given are those
	local results, rejected = {}, {}
	if #finalists > 0 then
		local realBase = recheck({ config = config }, base, c)
		local was = {}
		for _, v in ipairs(realBase.violations) do was[v.stat] = v.value or 0 end
		for _, r in ipairs(finalists) do
			local sc = merge(options, r.picked, config)
			local labels, sum = {}, 0
			for _, i in ipairs(r.picked) do labels[#labels + 1] = options[i].label; sum = sum + (gainOf(alone[i].value, b0) or 0) end
			local ok, full_ = pcall(recheck, sc, r.out, c)
			if not ok then rejected[#rejected + 1] = { changes_made = labels, why = { tostring(full_) } }
			else
				local list = broken(full_.all, realBase.all, was)
				local v = full_.all[objective] or 0
				if #list > 0 or v <= (realBase.all[objective] or 0) then rejected[#rejected + 1] = { changes_made = labels, why = #list > 0 and list or { "no gain in the full calculation" } }
				else
					sc.config = nil
					results[#results + 1] = { changes_made = labels, objective_value = num(v), gain_pct = gainOf(v, realBase.all[objective]), sum_of_gains_alone_pct = #r.picked > 1 and num(sum) or nil,
						price = r.price > 0 and num(r.price) or nil, passive_points = r.points ~= 0 and r.points or nil, changes = deltas(realBase.real, full_.real),
						simulation_was_off = full_.differs, scenario = sc }
				end
			end
		end
		table.sort(results, function(x, y)
			if x.objective_value ~= y.objective_value then return x.objective_value > y.objective_value end
			if (x.price or 0) ~= (y.price or 0) then return (x.price or 0) < (y.price or 0) end
			return (x.passive_points or 0) < (y.passive_points or 0)
		end)
		for i = #results, limit + 1, -1 do results[i] = nil end
	end
	-- What was strongest but not allowed: often the next thing the player asks
	local blocked
	for _, r in ipairs(level) do if not r.ok and (not blocked or r.value > blocked.value) then blocked = r end end
	for _, r in pairs(alone) do if not r.ok and (not blocked or r.value > blocked.value) then blocked = r end end
	if blocked and blocked.value > (results[1] and results[1].objective_value or b0) then
		local labels = {}
		for _, i in ipairs(blocked.picked) do labels[#labels + 1] = options[i].label end
		blocked = { changes_made = labels, simulated_gain_pct = gainOf(blocked.value, b0), breaks = blocked.broken }
	else blocked = nil end
	return {
		objective = objective, base_value = num(b0), enemy = enemyInfo(), config = config, options = #options, evaluated = evaluated, every_pair_tried = allPairs and not outOfTime or false,
		stopped_early = outOfTime or nil, results = results, rejected_on_recheck = #rejected > 0 and rejected or nil, strongest_not_allowed = blocked,
		options_failed = #failed > 0 and failed or nil, notes = #notes > 0 and notes or nil,
		no_result = #results == 0 and "No combination raises the objective within the constraints, the budget and the points available." or nil,
		note = "Nothing was changed. results: each was made for real in PoB, saved, opened again and computed in full, and its numbers are those (simulation_was_off: where the fast search differed). sum_of_gains_alone_pct against gain_pct shows how much the changes help or hinder each other. " ..
			"Larger combinations grow from the best smaller ones: good, not a proven optimum. Life, EnergyShield and TotalEHP may not drop by more than defence_tolerance_pct. A support swap can lose something PoB does not count (area, duration, a mechanic): say what the old one does and ask. " ..
			"Prices are the caller's: the total of the options taken. scenario goes to pob_apply as it is, once the player agrees.",
	}
end
end
