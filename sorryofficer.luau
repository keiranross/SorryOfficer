--!strict
-- Sorry Officer! - police pull you over for speeding and running red lights.
--
-- Police cars already driving around the city now watch the road. If one of
-- them sees you speeding or driving through a red light, it puts its lights
-- and siren on and follows you. Pull over and stop: the officer gets out,
-- walks up to your window and writes you a ticket, then drives on. Drive off
-- instead, and you're wanted.
--
-- Speeding: faster than the road's speed limit (the game's own limit for the
-- road you're on) by more than the slack below, for a couple of seconds.
-- Red lights: the game marks a car that is waiting at a red light. Drive past
-- one going the same way as it, and you've gone through the red. Turning at a
-- light is never counted, and a light with no car waiting at it can't be seen.
--
-- A police car has to be near enough to see it. Nothing happens while you're
-- wanted already, driving a police car, or on duty in viDuty.
--
-- The ticket is paid from your cash, and from your bank when your cash isn't
-- enough (pay_tickets below).
--
-- Police near you pull over other drivers they see speeding too: the driver
-- pulls in to the side of the road, the police car parks behind, and the
-- officer walks up to the driver's window, then both drive on.
--
-- The game has few police cars on the road, so this adds some: extra police
-- patrols drive around near you (extra_patrols below; 0 for none). Each is a
-- police car with one officer, put on a road out of sight and left to drive
-- around like any other car; one far behind you is let go and the game
-- clears it like any car, and a new one comes in somewhere near you.
--
-- Change a setting and save the file: VISE reloads the script at once.

local SETTINGS = {
	-- What police pull you over for.
	speeding = true,
	red_lights = true,

	-- How far over the limit you may go before it counts, in mph.
	speed_slack_mph = 8,
	-- Show speeds in km/h on the ticket instead of mph.
	metric = false,

	-- How near a police car must be to see what you did, in metres.
	police_see_m = 60,

	-- The wanted level you get for driving off. 0: you just get away.
	wanted_if_you_drive_off = 2,
	-- Over the limit by this much (mph), police don't stop you: you're wanted
	-- at once at the level above. 0: never.
	wanted_over_mph = 60,

	-- Extra police patrols kept driving around near you (the game has few).
	-- 0: only the game's own police cars.
	extra_patrols = 4,

	-- Take the ticket's money from your cash (then your bank). false: you get
	-- the ticket but keep your money.
	pay_tickets = true,

	-- Police near you pull over other drivers who speed, at most one every
	-- this many seconds. 0: never.
	pull_over_others_every_s = 90,
}

local function log(m: string)
	vise.log("sorryofficer: " .. m)
end

local function num(name: string, default: number, lo: number, hi: number): number
	local v = (SETTINGS :: any)[name]
	if type(v) == "number" and v == v then
		return math.clamp(v, lo, hi)
	end
	log("setting " .. name .. " should be a number: using " .. default)
	return default
end
local function flag(name: string, default: boolean): boolean
	local v = (SETTINGS :: any)[name]
	if type(v) == "boolean" then
		return v
	end
	log("setting " .. name .. " should be true or false: using " .. tostring(default))
	return default
end

local MPH = 2.236936292 -- m/s to mph
local WATCH_SPEED = flag("speeding", true)
local WATCH_RED = flag("red_lights", true)
local SLACK = num("speed_slack_mph", 8, 0, 50) / MPH -- m/s
local METRIC = flag("metric", false)
local SEE_M = num("police_see_m", 60, 10, 200)
local WANTED = math.floor(num("wanted_if_you_drive_off", 2, 0, 5))
local EXTREME = num("wanted_over_mph", 60, 0, 200) / MPH -- m/s, 0 = never
local PATROLS = math.floor(num("extra_patrols", 4, 0, 12))
local PAY = flag("pay_tickets", true)
local OTHERS_EVERY = num("pull_over_others_every_s", 90, 0, 3600) -- 0 = never

local POLL_S = 0.25
local SPEED_HOLD_S = 2.0 -- speeding this long counts
local RED_NEAR_M = 35.0 -- cars this near are watched for a red light
local RED_SAME_DEG = 30.0 -- a waiting car within this of your heading goes your way
local RED_PASS_M = 12.0 -- this far past a waiting car's middle: you went through (3 caught right turns on red)
local RED_SIDE_M = 8.0 -- within this of its line (the lanes beside it)
local RED_MIN_V = 5.0 -- going at least this fast
local PENDING_S = 25.0 -- a police car that saw you waits this long for you to pass it
local BEHIND_M = 4.0 -- the police car this far behind you: it lights you up
local COMPLY_S = 35.0 -- to stop after the lights go on
local ESCAPE_M = 220.0 -- this far from the police car while it follows: you drove off
local STOPPED_V, STOPPED_S = 1.0, 1.5 -- slower than this for this long: stopped
-- Parking behind you (as viDuty's backup units park): PARK_BACK_M behind your
-- car's middle, PARK_SIDE_M to the traffic side; slow within PARK_CLOSE_M.
local PARK_BACK_M, PARK_SIDE_M = 9.0, 1.5
local PARK_FAR_V, PARK_CLOSE_V, PARK_FLAGS, PARK_STOP_M = 15.0, 7.0, 0xC003F, 3.0
local PARK_CLOSE_M, PARK_THERE_M, PARK_NEAR_M, PARK_GIVE_UP_S = 30.0, 3.5, 12.0, 25.0
local WALK_GIVE_UP_S = 30.0 -- the officer writes it wherever they are after this
local WINDOW_M = 2.6 -- the officer at your window
local TICKET_S = 4.0 -- the officer stays this long after the ticket
local DRIVE_OFF_M = 15.0 -- from where you stopped, while the officer is out: you drove off
local COOLDOWN_S = 60.0 -- after a stop, before the next
local FOLLOW_V, FOLLOW_GAP_M, FOLLOW_FLAGS = 40.0, 8.0, 0xC0036
local WANDER_V, WANDER_FLAGS = 15.0, 0x104083
local ENTER_WARP_MS = 20000
local VEHICLES = 2 -- _GET_ENTITIES_NEAR_POINT: vehicles
local POLICE_CLASS = 18
local RED_FINE = 200
-- Extra patrols (the way viDuty's backup units are made, live since 2026-12-11).
-- Each patrol is the police of the area its road is in (2026-12-18 user: Hamlet's
-- cars turned up everywhere): the game's map of police areas
-- (LAW::_GET_JURISDICTION_AT_COORDS), the agency's car, its livery (a game preset)
-- and its street officers. From viDuty's agencies.luau, where each was seen live.
local STANIER = "0xBF0A70C52349C98F" -- stanierg2
local LOWLINE = "0xE72C86983FEF4C16" -- lowline
local MONTAGNE = "0xAB8A9425D879B1C4" -- montagne, an SUV
-- Key Lento's white car isn't a preset: the game's own car's mod items (slot, item, ...),
-- put on after the preset.
local KL_LOOK = {
	0xD418625E, 0x07A3F7C0, 0x02C719AD, 0x1A0723F2, 0x03BC4FB4, 0x31CA7EF5, 0x05271C29, 0x3FEE5791,
	0x07A2ACF0, 0xE3CE7611, 0x07BE9004, 0xD68406E6, 0x07FD5385, 0x86DC1A2A, 0x0C11AE5A, 0xB0CE883C,
	0x0D18AAB9, 0xFA62E35F, 0x0DE015EA, 0xDF75618D, 0x10D5FCF9, 0x708876EB, 0x1324C9DA, 0xEAB2BA57,
	0x142F3ECC, 0x5131CA5F, 0x1466F110, 0x951D9C0C, 0x17937B6A, 0xC2864E17, 0x18EC47FB, 0x3A5E7F0C,
	0x1E07A7C7, 0xF80F7138, 0x1FD596CB, 0x6FDFBF3F, 0x20DF7F59, 0x670F8D4C, 0x216993EA, 0x7CE5ED10,
	0x228A800E, 0x18B078D1, 0x24CA341C, 0x3BB5C845, 0x25A87527, 0x415E8319, 0x287B46B3, 0xF8273C61,
	0x2964C66A, 0x7E6C0562, 0x2A8F6816, 0x0EAC3BE5, 0x2AA9244F, 0x683F9392, 0x2B81A780, 0x05F50F71,
	0x2D2757FB, 0x8C8BC67F, 0x2FBB0D9A, 0xB2BFA7A8, 0x312AAB15, 0xDE6C6DB6, 0x3140AEBB, 0x172CC303,
	0x32A87BF6, 0x0D8A2752, 0x33AA7C14, 0x02D41A6B, 0x341C88CA, 0xC90F0651, 0x34396D26, 0xBC61F4C6,
	0x357978A1, 0x13DFA405, 0x35C7E31D, 0xC59A03AB, 0x36CEDDE9, 0xD10FED8F, 0x3932473B, 0x02BEEEEE,
	0x39D5E253, 0x9BEE0758, 0x3B15E7E2, 0xB7EC0DD7, 0x3C1EC8FF, 0xCF38E03F, 0x3D40B0E3, 0x7062DED2,
	0x3DAFD9EE, 0x105DBED7, 0x3E6B7CF0, 0xD2F9D6BD, 0x3FF7D4B1, 0x156E2DA0, 0x40665BB5, 0x5AA7D621,
	0x40C38113, 0x83F17461, 0x40F88895, 0xF1CF0D89, 0x41504F3F, 0x19E54102, 0x41842DC9, 0x9CCD770E,
	0x41B9EDE0, 0x67D53B08, 0x41D16C7E, 0x68BC3B8F, 0x4B9516FD, 0x5DBE22D4, 0x4FD7AD01, 0x1771567A,
	0x52A6543A, 0x2A5CA4F2, 0x53A49CE6, 0xB8A8476E, 0x5421DE2E, 0xCBA0E700, 0x562E47CD, 0x9F3E274A,
	0x568C4DC1, 0xE07E9B46, 0x578961CD, 0x6EA87D37, 0x578DE5E6, 0xFB968D63, 0x59682587, 0xF95B2EB3,
	0x59F17AF5, 0xF3DD47EF, 0x5A3D8325, 0xF124D5AA, 0x5C667635, 0x6E48E7FB, 0x5D7B0C1C, 0x6CD224D5,
	0x5DEA4CAC, 0xBBDE1E93, 0x5FBD8E4D, 0x9F2E474B, 0x610A5726, 0x39C92275, 0x624C7A83, 0xD2A86560,
	0x632B6F33, 0x80A306CF, 0x635872AA, 0x6F5E90CB, 0x673756C7, 0xDC4AC3FF, 0x6B020859, 0x674D1AA8,
	0x6BB95519, 0xE98F6CA0, 0x6DE8311A, 0x547568B0, 0x6E24E5B7, 0x4FD248B1, 0x6F642B5A, 0xB5B05FD4,
	0x7057084C, 0xEB30AAFB, 0x72C8FC3A, 0x4F1B49CC, 0x737522EC, 0x1C06D296, 0x73CEB82F, 0xFDDE2F44,
	0x75139CD6, 0x3D6B5B2B, 0x75939B79, 0xF3228B66, 0x76694229, 0x46564C08, 0x76EA25FC, 0xBCF151CD,
	0x77246EEA, 0xD238666F, 0x77EB1976, 0xA47C7007, 0x7CBF2DCE, 0x42F9FBFD, 0x7EB78BC5, 0x97452B3F,
	0x7F520968, 0xC3A8A3FB, 0x805D8F10, 0xFEC0D8CA, 0x814A6407, 0x615DD057, 0x815F9AAD, 0x24D289D8,
	0x838441F1, 0x9AEAD1E9, 0x85BCBEED, 0xF20D3E14, 0x85BE39BE, 0x56544852, 0x88084838, 0x2A99048E,
	0x892F1B11, 0x89F1A5A2, 0x89FF4ACF, 0x5497BF7D, 0x8A28644C, 0xBAE6A806, 0x8A2D1486, 0x2798DA69,
	0x8AC08784, 0x9D6D6B4C, 0x8BE1DC83, 0xB652A0BB, 0x8C570222, 0x3A402C7E, 0x8DE64860, 0xA86B1720,
	0x8ECA95B0, 0x876F6D18, 0x96853611, 0x5EFDCEED, 0x96E85435, 0x785D7AF9, 0x9E63D3EB, 0x5B57D780,
	0x9F20AA3F, 0x09AD1256, 0x9FF02482, 0x866734BD, 0xA008B82C, 0x19F49B7B, 0xA00E9BB6, 0xFFE8F2C5,
	0xA0E3AB7F, 0xA8864ED1, 0xA239AC32, 0x56DFECD0, 0xA352D2D2, 0x232BE68A, 0xA3F3538A, 0x454727A6,
	0xA4148D12, 0x81C0C69B, 0xA4A1D57E, 0x4B253772, 0xA6C3459D, 0xC7962957, 0xAACA74E4, 0xD114C808,
	0xAACE9DA3, 0x89F88AB3, 0xAB14FFE1, 0x4BE56A14, 0xACE68306, 0xBE2AB100, 0xAD04B881, 0x8F6C99F0,
	0xB3749B39, 0x9DBF0777, 0xB4E0AA5F, 0x80DEA2CE, 0xC22B0BD3, 0xFB76CEB1, 0xC98DBEA6, 0x9B0D2C20,
	0xCDAC6FC5, 0x0180C1FB, 0xCE34FE6B, 0x78A686BB, 0xCEC314C1, 0xE07DBDEE, 0xD0A80A29, 0x70BA620A,
	0xD24D2E65, 0x66579EB2, 0xD489479D, 0xFC702453, 0xD628C6AD, 0x009A9996, 0xDA607094, 0xC387ADFC,
	0xDB0D6047, 0x79BD3C46, 0xDD9E4400, 0xF33FD98E, 0xDDF53267, 0xFDC9D78A, 0xDE13880B, 0xA2F413D8,
	0xE2F7859B, 0xFB34BC59, 0xE68E11F7, 0x0D4B6F95, 0xE74062BD, 0xD8F61C7F, 0xF225A922, 0xEF330996,
	0xF50312CD, 0x5ECF4C3F, 0xF8451DD4, 0x4B52FC69, 0xF9391309, 0x9F2C2BE3, 0xFAD87EE4, 0x99F16C5D,
	0xFD903EB7, 0x74151025, 0xFDB508CB, 0x07446F7B,
}
type Agency = { name: string, car: string, preset: number, officers: { string }, look: { number }?, x: number, y: number }
local VB_OFFICERS = { "0x0BAF7D0D002F6FFE", "0x104FC936332E200B" } -- Vice Beach's (Vice City's own are on bikes)
local AGENCIES: { [string]: Agency } = {
	vcpd = { name = "Vice City", car = LOWLINE, preset = 0xA8CE1EF9, officers = VB_OFFICERS, x = -672, y = -386 },
	vbpd = { name = "Vice Beach", car = STANIER, preset = 0xD75192A7, officers = VB_OFFICERS, x = 1314, y = 1184 },
	vdpd = { name = "Vice-Dale", car = MONTAGNE, preset = 0x38332F67, officers = VB_OFFICERS, x = -2661, y = -1763 },
	hapd = { name = "Hamlet", car = STANIER, preset = 0x2CA274DE, officers = { "0xEAF0F93068C22048", "0x2B13D818F3E5E50D" }, x = -2761, y = -3272 },
	capd = { name = "Capri", car = STANIER, preset = 0xD75192A7, officers = { "0x2E713F3A837DDE71", "0xED75019EC9F6E151" }, x = -6982, y = 262 },
	klpd = { name = "Key Lento", car = MONTAGNE, preset = 0x6FCF6F64, officers = { "0x22E42094ED6623D4", "0x771F3F79D38015C0" }, look = KL_LOOK, x = -2601, y = -6309 },
	abpd = { name = "Ambrosia", car = LOWLINE, preset = 0xA8CE1EF9, officers = { "0xB6CC503E51E60839", "0x5EAA8DB4E0D4C9EB" }, x = -2827, y = 3875 },
	pgpd = { name = "Port Gellhorn", car = STANIER, preset = 0xD75192A7, officers = { "0x9A48388B0AD1E29F", "0x420981563ABB7F00" }, x = -6492, y = 3933 },
	kcso = { name = "Kelly County", car = STANIER, preset = 0x7F8AE636, officers = { "0x5F3CE8B799B5FDBD", "0x3B070EE77EACCE7E" }, x = -5306, y = -3856 },
	lcso = { name = "Leonard County", car = MONTAGNE, preset = 0x9C9F68DE, officers = { "0x95B5EA049863CC93", "0xC3710A826B814AD4" }, x = -5999, y = 3079 },
	lxso = { name = "Lummox County", car = STANIER, preset = 0x8BDE041C, officers = { "0x59D92C7037B22B6B", "0x04A809E3AC04CBC5" }, x = -1348, y = 4285 },
	mcso = { name = "Mariana County", car = STANIER, preset = 0x7F8AE636, officers = { "0xFCD7E3A6DE7A1CA3", "0xD76B8C486AFE330F" }, x = -4335, y = 6947 },
}
local AREAS: { [number]: { key: string } } = {
	[0x53D45990] = { key = "vcpd" }, -- Vice City
	[0xDB11C23A] = { key = "vbpd" }, -- Vice Beach
	[0x47BB00B2] = { key = "vbpd" }, -- Vice Beach, north
	[0x9AAAA694] = { key = "vbpd" }, -- the island south of Vice Beach
	[0xDAD12E19] = { key = "vdpd" }, -- around Vice City
	[0xDA5E32BB] = { key = "vdpd" }, -- the airport side
	[0x57F0D646] = { key = "hapd" }, -- Hamlet
	[0x8DFE5035] = { key = "hapd" }, -- east of Hamlet
	[0x439D2706] = { key = "klpd" }, -- Key Lento
	[0x73D3DF94] = { key = "abpd" }, -- Ambrosia
	[0x93F4EB89] = { key = "pgpd" }, -- Port Gellhorn
	[0x14B57221] = { key = "capd" }, -- Capri
	[0x0812EE80] = { key = "kcso" }, -- the south-west
	[0x821D7253] = { key = "kcso" }, -- a town in it
	[0x95A35AF4] = { key = "kcso" }, -- its far south-west
	[0x78A5CFCD] = { key = "lcso" }, -- the west
	[0x593A247C] = { key = "lcso" },
	[0x4D3B385A] = { key = "lcso" },
	[0x4F04612E] = { key = "lcso" },
	[0x3241908D] = { key = "lxso" }, -- north of Vice City
	[0x85B035DD] = { key = "lxso" }, -- a town in it
	[0x1D77E76C] = { key = "lxso" }, -- a town on its coast
	[0x6ECDB4D4] = { key = "mcso" }, -- the north
	[0xC327C530] = { key = "mcso" },
	[0xFF5B0FFF] = { key = "mcso" },
}
local SPAWN_MIN_M, SPAWN_MAX_M = 140.0, 230.0 -- a new patrol's road, this far from you
local LET_GO_M = 420.0 -- a patrol this far away is let go
local SPAWN_EVERY_S = 4.0 -- at most one new patrol this often
local FIND_M = 12.0 -- a new car or officer is looked for this close to where it was asked
-- A patrol at rest this long (not in a stop) is set driving again; at rest that long
-- once more, it's retired: sent far away once you can't see it (2026-12-17 player
-- report: one stood by their house for good). A script can't delete people
-- (DELETE_PED looks up a game script thread), so they go out of the game's range.
local STUCK_S = 45.0
local SEND_AWAY_M = 600.0
local MISSION_LOOK_S = 1.0 -- how often the game is asked whether a mission is on
-- A police car following you that has fallen this far behind gets more engine power
-- (as viDuty's units had) until it's back within BOOST_TO_M (player report: speeders
-- got away before the officer could catch up).
local BOOST_FROM_M, BOOST_TO_M, BOOST = 45.0, 25.0, 1.5
local MAKE_POLLS = 24 -- a step that hasn't worked in this many polls: given up
-- The player's money buckets (VISE::_ADD_CASH).
local WALLET, BANK = 0x96F2DE61, 0x545AA73A
-- Other drivers pulled over.
local OTHER_FIRST_S = 30.0 -- the first look, this long after the script starts
local OTHER_LOOK_S = 1.0 -- police near you look this often
local OTHER_NEAR_M = 150.0 -- police cars this near you watch other drivers
local OTHER_SEE_M = 45.0 -- a car this near ahead of a police car, going its way, is seen
local OTHER_SLACK = 12 / MPH -- other drivers this far over the limit (m/s)
local OTHER_CHANCE = 0.35 -- a seen speeder is pulled over this often
local OTHER_FAR_M = 350.0 -- you this far from the stop: it's let go
local OTHER_PULL_AHEAD_M, OTHER_PULL_SIDE_M, OTHER_PULL_V = 35.0, 3.0, 8.0
local OTHER_TALK_S = 8.0 -- the officer at the other driver's window this long

local function call(name: string, sig: string, ...: any): (boolean, ...any)
	return pcall(vise.native.call, name, sig, ...)
end
local function valid(h: any): boolean
	return type(h) == "string" and vise.native.handle_valid(h)
end
local function position(e: string): (number?, number?, number?)
	local ok, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", e, true)
	if ok and type(x) == "number" then
		return x, y, z
	end
	return nil, nil, nil
end
local function speed(e: string): number
	local ok, v = call("ENTITY::GET_ENTITY_SPEED", "h->f32", e)
	return if ok and type(v) == "number" then v else 0
end
local function heading(e: string): number?
	local ok, h = call("ENTITY::GET_ENTITY_HEADING", "h->f32", e)
	return if ok and type(h) == "number" then h else nil
end
local function forward(e: string): (number?, number?)
	local ok, x, y = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", e)
	if ok and type(x) == "number" then
		return x, y
	end
	return nil, nil
end
local function distance(a: string, b: string): number
	local ax, ay, az = position(a)
	local bx, by, bz = position(b)
	if ax == nil or bx == nil then
		return math.huge
	end
	return math.sqrt(((ax :: number) - (bx :: number)) ^ 2 + ((ay :: number) - (by :: number)) ^ 2
		+ ((az :: number) - (bz :: number)) ^ 2)
end
local function angle_between(a: number, b: number): number
	local d = math.abs(a - b) % 360
	return if d > 180 then 360 - d else d
end

-- The vehicles within r of a point: the game's entity list in an itemset.
local function cars_near(x: number, y: number, z: number, r: number): { string }
	local list: { string } = {}
	local ok_set, set = call("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
	if not ok_set then
		return list
	end
	if call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, r, set, VEHICLES) then
		local ok_n, n = call("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set)
		for i = 0, (if ok_n then n else 0) - 1 do
			local ok_item, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
			if ok_item then
				local ok_car, car = call("MISC::_GET_VEHICLE_FROM_INDEXED_ITEM", "i32->h", item)
				if ok_car and valid(car) then
					table.insert(list, car)
				end
			end
		end
	end
	call("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
	return list
end

local ours: { [string]: string } = {} -- our patrol cars: car -> officer
local function is_police_car(car: string): boolean
	if ours[car] ~= nil then
		return true
	end
	local ok, law = call("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", car)
	if ok and law == true then
		return true
	end
	local ok_c, class = call("VEHICLE::GET_VEHICLE_CLASS", "h->i32", car)
	return ok_c and class == POLICE_CLASS
end
local function driver_of(car: string): string?
	local ok, d = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, -1)
	if not ok or not valid(d) then
		return nil
	end
	local ok_dead, dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", d)
	return if ok_dead and dead ~= true then d else nil
end
local function wanted_level(me: string): number
	local ok, level = call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
	return if ok and type(level) == "number" then level else 0
end
local function notice(kind: string, title: string?, body: string, seconds: number)
	local ok, id, why = pcall(vise.gameui.notice, kind, title, body, nil, seconds)
	if not ok or type(id) ~= "number" then
		log("notice not shown (" .. tostring(if ok then why else id) .. "): " .. (title or "") .. " " .. body)
	end
end
local function say_speed(mps: number): string
	if METRIC then
		return math.floor(mps * 3.6 + 0.5) .. " km/h"
	end
	return math.floor(mps * MPH + 0.5) .. " mph"
end

-- The ticket's money: from your cash, then your bank. Nil when VISE can't
-- take money here (no VISE::_ADD_CASH, or the inventory isn't ready).
local function take_from(bucket: number, want: number): number?
	local ok, have = call("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	if not ok or type(have) ~= "number" or have < 0 then
		return nil
	end
	local take = math.min(have, want)
	if take <= 0 then
		return 0
	end
	local ok_take, left = call("VISE::_ADD_CASH", "u32,i64->i64", bucket, -take)
	if not ok_take or type(left) ~= "number" or left < 0 then
		return nil
	end
	return have - left
end
local function pay(total: number): string
	if not PAY or total <= 0 then
		return ""
	end
	local cash = take_from(WALLET, total)
	if cash == nil then
		log("ticket not paid: VISE couldn't take money")
		return ""
	end
	local bank = 0
	if (cash :: number) < total then
		bank = take_from(BANK, total - (cash :: number)) or 0
	end
	local paid = (cash :: number) + bank
	log(string.format("paid $%d: $%d cash, $%d bank", paid, cash :: number, bank))
	if paid < total then
		return string.format(" You could only pay $%d.", paid)
	end
	return if bank == 0 then " Paid from your cash." elseif cash == 0 then " Paid from your bank." else " Paid from your cash and bank."
end

-- viDuty tells every script when you go on or off duty.
local on_duty = false
vise.events.on("police.duty", function(p: any)
	on_duty = type(p) == "table" and p.on == true
end)

type Offence = { kind: string, what: string, fine: number }
type Cop = { car: string, driver: string }
local state = "watch" -- watch, follow, halt, walk, ticket, leave
local cop: Cop? = nil
local offences: { Offence } = {}
local since_poll, state_t, cooldown = 0, 0, 0
local speeding_for, worst_over, worst_speed, worst_limit = 0, 0, 0, 0
local waiting: { [string]: boolean } = {} -- cars waiting at a red light ahead of you
local stopped_for = 0
local stop_x, stop_y = 0, 0
local told_fight = false -- the officer turning on you, logged once a stop
local seen_red = false
-- Seen by a police car that isn't behind you yet.
type Pending = { cop: Cop, t: number }
local pending: Pending? = nil -- the first red-light native answer, logged once

-- The game's own police (live 2026-12-16: about ten officers came to a stop, and one
-- kept following after it): during a stop what happens isn't reported as a crime
-- (viDuty's three law bits on you), and at its end a wanted score the game kept
-- without stars is cleared, so its police stand down.
local LAW_BITS = { "LAW::_SET_ALL_PEDS_IGNORE_PED_CRIMES", "LAW::_SUPPRESS_WITNESSES_FOR_PED", "LAW::_SUPPRESS_WITNESS_REPORTS_FOR_PED" }
local law_held: string? = nil
local function law_quiet(me: string?, on: boolean)
	local who = if on then me else law_held
	if who == nil then
		return
	end
	for _, name in LAW_BITS do
		call(name, "h,b->", who, on)
	end
	law_held = if on then who else nil
end
local function wanted_score(me: string): number
	local ok, score = call("LAW::GET_WANTED_SCORE", "h->i32", me)
	return if ok and type(score) == "number" then score else 0
end
local function calm_game(me: string, why: string)
	local score = wanted_score(me)
	if score > 0 and wanted_level(me) == 0 then
		call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", me)
		log(string.format("the game's wanted score %d cleared (%s)", score, why))
	end
end

-- Police near you, for the log: cars (how many ours) and the game's wanted score.
local function police_near(me: string): string
	local x, y, z = position(me)
	if x == nil then
		return "?"
	end
	local cars, mine_n = 0, 0
	for _, car in cars_near(x :: number, y :: number, z :: number, 80) do
		if is_police_car(car) then
			cars += 1
			if ours[car] ~= nil then
				mine_n += 1
			end
		end
	end
	return string.format("%d police cars within 80 m (%d ours), wanted score %d", cars, mine_n, wanted_score(me))
end

local last_me: string? = nil
local function set_state(s: string)
	log("state " .. state .. " -> " .. s .. (if last_me ~= nil then "; " .. police_near(last_me :: string) else ""))
	state, state_t = s, 0
end

-- The police car pulling over another driver, if any (set further down).
local other_cop: string? = nil

-- The police car nearest to you that can see you, or nil.
local function watching_cop(me: string, mine: string): Cop?
	local x, y, z = position(me)
	if x == nil then
		return nil
	end
	local best: Cop?, best_d = nil, math.huge
	for _, car in cars_near(x :: number, y :: number, z :: number, SEE_M) do
		if car ~= mine and car ~= other_cop and is_police_car(car) then
			local d = driver_of(car)
			if d ~= nil and d ~= me then
				local dist = distance(car, me)
				if dist < best_d then
					best, best_d = { car = car, driver = d }, dist
				end
			end
		end
	end
	return best
end

local function lights(car: string, on: boolean)
	call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS", "h,b->", car, on)
	call("VEHICLE::SET_VEHICLE_SIREN", "h,b->", car, on)
end

-- Lets the officer go back to driving around.
local function release(c: Cop)
	if valid(c.car) then
		lights(c.car, false)
		call("VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT", "h->", c.car)
	end
	if valid(c.driver) then
		call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", c.driver, false)
		if valid(c.car) then
			call("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", c.driver, c.car, WANDER_V, WANDER_FLAGS, false)
		end
	end
end

local boost_car: string? = nil -- the police car following you, with more power while far behind
local after: { cop: Cop, t: number, told: number }? = nil -- the last stop's police car, watched 30 s
local function finish(why: string)
	log("stop over: " .. why)
	law_quiet(nil, false)
	if last_me ~= nil and string.sub(why, 1, 5) ~= "drove" and why ~= "far too fast" and why ~= "a mission started" then
		calm_game(last_me :: string, "stop over")
	end
	if cop ~= nil then
		after = { cop = cop :: Cop, t = 0, told = 0 }
	end
	cop, offences, waiting = nil, {}, {}
	speeding_for, worst_over = 0, 0
	boost_car = nil
	cooldown = COOLDOWN_S
	set_state("watch")
end

local function make_wanted(me: string, why: string)
	law_quiet(nil, false)
	if WANTED > 0 and wanted_level(me) < WANTED then
		call("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", me, WANTED)
	end
	log("wanted: " .. why)
	notice("tip", nil, why, 5)
end

-- The police car's drive to its spot behind you: slow for the last stretch.
local park_x, park_y, park_z, park_close = 0, 0, 0, false
local function drive_to_spot(c: Cop, close: boolean)
	call("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u32,i32,f32,f32->", c.driver, c.car, park_x, park_y, park_z,
		if close then PARK_CLOSE_V else PARK_FAR_V, 0, 0, PARK_FLAGS, PARK_STOP_M, PARK_CLOSE_M + 10)
end

local function start_stop(me: string, mine: string, c: Cop)
	cop = c
	call("PED::SET_DRIVER_ABILITY", "h,f32->", c.driver, 1.0)
	call("PED::SET_DRIVER_AGGRESSIVENESS", "h,f32->", c.driver, 1.0)
	told_fight = false
	law_quiet(me, true)
	local whats = {}
	for _, o in offences do
		table.insert(whats, o.what)
	end
	log(string.format("pulled over for %s (police car %.0f m away, %s)", table.concat(whats, ", "), distance(c.car, me),
		if ours[c.car] ~= nil then "one of our patrols" else "the game's own"))
	call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", c.driver, true)
	lights(c.car, true)
	call("TASK::TASK_VEHICLE_FOLLOW", "h,h,h,f32,i32,i32,b->", c.driver, c.car, mine, FOLLOW_V, FOLLOW_FLAGS, FOLLOW_GAP_M, false)
	notice("big", "PULL OVER", "Police want you to stop. Pull over and wait.", 5)
	stopped_for = 0
	set_state("follow")
end

-- One offence of each kind a stop; speeding keeps your worst (live 2026-12-16: while
-- the police car waited for you to pass it, every poll added another speeding line).
local function add(kind: string, what: string, fine: number)
	for _, o in offences do
		if o.kind == kind then
			if fine >= o.fine then
				o.what, o.fine = what, fine
			end
			return
		end
	end
	table.insert(offences, { kind = kind, what = what, fine = fine })
end

local function speeding_fine(over_mps: number): number
	local over = over_mps * MPH
	return if over < 10 then 75 elseif over < 15 then 150 elseif over < 20 then 225 elseif over < 30 then 300 else 450
end

-- Speeding, watched each poll: returns true when it counts.
local function check_speed(mine: string, dt: number): boolean
	local ok, limit = call("VEHICLE::_GET_SEGMENT_SPEED_LIMIT_FOR_VEHICLE", "h,b->f32", mine, false)
	if not ok or type(limit) ~= "number" or limit < 2 or limit > 60 then
		speeding_for = 0
		return false
	end
	local v = speed(mine)
	local over = v - limit
	if over > SLACK then
		speeding_for += dt
		if over > worst_over then
			worst_over, worst_speed, worst_limit = over, v, limit
		end
	else
		speeding_for, worst_over = 0, 0
	end
	return speeding_for >= SPEED_HOLD_S
end

-- Red lights: cars ahead waiting at one, then you passing them going their way.
local function check_red(me: string, mine: string): boolean
	local v = speed(mine)
	local my_h = heading(mine)
	local x, y, z = position(mine)
	local fx, fy = forward(mine)
	if my_h == nil or x == nil or fx == nil then
		return false
	end
	local ran = false
	local still: { [string]: boolean } = {}
	for _, car in cars_near(x :: number, y :: number, z :: number, RED_NEAR_M) do
		if car ~= mine then
			local ok, at_red = call("VEHICLE::IS_VEHICLE_STOPPED_AT_TRAFFIC_LIGHTS", "h->b", car)
			if not seen_red then
				seen_red = true
				log("red-light check: first answer " .. tostring(at_red) .. " (" .. tostring(ok) .. ")")
			end
			local h = heading(car)
			if ok and at_red == true and h ~= nil and angle_between(h, my_h :: number) < RED_SAME_DEG then
				local cx, cy = position(car)
				local cfx, cfy = forward(car)
				if cx ~= nil and cfx ~= nil then
					local dx, dy = (x :: number) - (cx :: number), (y :: number) - (cy :: number)
					local along = dx * (cfx :: number) + dy * (cfy :: number) -- you, ahead of the car's middle
					local side = math.abs(dx * (cfy :: number) - dy * (cfx :: number))
					if along <= RED_PASS_M then
						still[car] = true -- not past it yet: watch it
					elseif waiting[car] and along > RED_PASS_M and side < RED_SIDE_M and v > RED_MIN_V
						and angle_between(h :: number, my_h :: number) < 25 then
						ran = true
					end
				end
			end
		end
	end
	waiting = still
	return ran
end

-- Extra patrols ------------------------------------------------------------

local function road_near(x: number, y: number, z: number): (number?, number?, number?, number?)
	local pos, dir = buffer.create(16), buffer.create(4)
	local ok, found = call("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", "v3,buf,buf,u32->b", x, y, z, pos, dir, 1)
	if not ok or found ~= true then
		return nil, nil, nil, nil
	end
	local nx, ny, nz = buffer.readf32(pos, 0), buffer.readf32(pos, 4), buffer.readf32(pos, 8)
	if nx ~= nx or math.abs(nx) > 1e6 or math.abs(ny) > 1e6 then
		return nil, nil, nil, nil
	end
	local h = buffer.readf32(dir, 0)
	if h ~= h or math.abs(h) > 1e4 then
		h = 0
	elseif math.abs(h) > 2 * math.pi + 0.01 then
		h = math.rad(h)
	end
	return nx, ny, nz, h
end

-- Entities of one kind near a point whose model is in `models`: handle -> model.
local function near_models(kind: number, x: number, y: number, z: number, models: { [string]: boolean }): { [string]: string }
	local found: { [string]: string } = {}
	local ok_set, set = call("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
	if not ok_set then
		return found
	end
	local getter = if kind == VEHICLES then "MISC::_GET_VEHICLE_FROM_INDEXED_ITEM" else "MISC::_GET_PED_FROM_INDEXED_ITEM"
	if call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, FIND_M, set, kind) then
		local ok_n, n = call("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set)
		for i = 0, (if ok_n and type(n) == "number" then n else 0) - 1 do
			local ok_item, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
			if ok_item then
				local ok_e, e = call(getter, "i32->h", item)
				if ok_e and valid(e) then
					local ok_m, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", e)
					if ok_m and type(model) == "string" and models[string.upper(model)] then
						found[e] = string.upper(model)
					end
				end
			end
		end
	end
	call("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
	return found
end

local OFFICER_SET: { [string]: boolean } = {}
for _, a in AGENCIES do
	for _, m in a.officers do
		OFFICER_SET[string.upper(m)] = true
	end
end

-- The agency whose area a point is in: the game's map, else the nearest centre.
local function agency_at(x: number, y: number, z: number): (Agency, string)
	local ok, id = call("LAW::_GET_JURISDICTION_AT_COORDS", "v3->u32", x, y, z)
	local area = if ok and type(id) == "number" then AREAS[id] else nil
	if area ~= nil and AGENCIES[area.key] ~= nil then
		return AGENCIES[area.key], "its area"
	end
	local best, best_d = AGENCIES.vcpd, math.huge
	for _, a in AGENCIES do
		local d = (a.x - x) ^ 2 + (a.y - y) ^ 2
		if d < best_d then
			best, best_d = a, d
		end
	end
	return best, string.format("nearest (area %s)", if ok then string.format("%08X", id or 0) else "?")
end

-- A look's mod items go on FIT_PER_POLL a poll, then each is read back and the
-- missing ones put on again (as viDuty's Util.fit_look).
local READ_ITEM, ADD_ITEM = "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE"
local PAINT1_SLOT, FIT_PER_POLL = 0xFDB508CB, 40
local fitting: { [string]: { look: { number }, i: number, pass: number, missed: number } } = {}
local function start_look(car: string, look: { number })
	local ok, paint = call(READ_ITEM, "h,u32->u32", car, PAINT1_SLOT)
	if not ok or type(paint) ~= "number" or paint == 0 or paint == 0xFFFFFFFF then
		log("patrol car's paint didn't read back: its look is left off")
		return
	end
	fitting[car] = { look = look, i = 1, pass = 1, missed = 0 }
end
local function fit_looks()
	for car, f in fitting do
		if not valid(car) then
			fitting[car] = nil
			continue
		end
		local n = #f.look // 2
		local last = math.min(n, f.i + FIT_PER_POLL - 1)
		for k = f.i, last do
			local slot, item = f.look[k * 2 - 1], f.look[k * 2]
			if f.pass == 1 then
				call(ADD_ITEM, "h,u32,b->", car, item, false)
			else
				local ok, got = call(READ_ITEM, "h,u32->u32", car, slot)
				if not (ok and got == item) then
					call(ADD_ITEM, "h,u32,b->", car, item, false)
					f.missed += 1
				end
			end
		end
		f.i = last + 1
		if f.i > n then
			if f.pass == 1 then
				f.pass, f.i = 2, 1
			else
				fitting[car] = nil
				log(string.format("patrol car's look on: %d items (%d put on twice)", n, f.missed))
			end
		end
	end
end

type Making = { step: string, polls: number, x: number, y: number, z: number, h: number, model: string,
	agency: Agency, car_set: { [string]: boolean },
	before: { [string]: string }, car: string?, asked: boolean }
local making: Making? = nil
local spawn_wait = 0
local no_spawn: string? = nil -- why patrols can't be made here, once known
local ped_kind: number? = nil -- the entity type that lists people (found by trying)

local function let_go(car: string, why: string)
	local officer = ours[car]
	ours[car] = nil
	if officer ~= nil and valid(officer) then
		call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", officer, false)
	end
	log("patrol let go: " .. why)
end

-- On screen (the game's camera), so nothing appears or vanishes in view.
local screen_x, screen_y = buffer.create(4), buffer.create(4)
local function point_on_screen(x: number, y: number, z: number): boolean
	local ok, on = call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, screen_x, screen_y)
	return ok and on == true
end
local function entity_on_screen(e: string): boolean
	local ok, on = call("ENTITY::IS_ENTITY_ON_SCREEN", "h->b", e)
	return not ok or on == true
end

local retiring: { [string]: string } = {} -- car -> officer: sent away once out of sight
local still: { [string]: number } = {} -- car -> seconds at rest
local nudged: { [string]: boolean } = {} -- set driving again once already
local function retire(car: string, why: string)
	retiring[car] = ours[car] :: string
	ours[car], still[car], nudged[car] = nil, nil, nil
	log("patrol retired: " .. why)
end
local function send_away(me: string, car: string, officer: string)
	local x, y, z = position(car)
	local mx, my = position(me)
	if x == nil or mx == nil then
		return
	end
	local dx, dy = (x :: number) - (mx :: number), (y :: number) - (my :: number)
	local d = math.sqrt(dx * dx + dy * dy)
	if d < 0.5 then
		dx, dy, d = 1, 0, 1
	end
	local tx, ty = (x :: number) + dx / d * SEND_AWAY_M, (y :: number) + dy / d * SEND_AWAY_M
	call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", car, tx, ty, z, false, false, false, 0.0)
	local ok_in, inside = call("PED::IS_PED_IN_VEHICLE", "h,h,b->b", officer, car, false)
	if valid(officer) and not (ok_in and inside == true) then
		call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", officer, tx + 3, ty, z, false, false, false, 0.0)
	end
end

local function count_ours(): number
	local n = 0
	for _ in ours do
		n += 1
	end
	return n
end

local function give_up(why: string)
	log("patrol not made: " .. why)
	if making ~= nil then
		call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", making.agency.car)
		call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", making.model)
	end
	making = nil
end

-- One step of making a patrol a poll, and letting far ones go.
local function patrols(me: string, dt: number, busy: string?, mission: boolean)
	local px, py, pz = position(me)
	if px == nil then
		return
	end
	fit_looks()
	-- Retired patrols leave once you can't see them.
	for car, officer in retiring do
		if not valid(car) then
			retiring[car] = nil
		elseif distance(car, me) > LET_GO_M or (distance(car, me) > 40 and not entity_on_screen(car)) then
			retiring[car] = nil
			send_away(me, car, officer)
			log("retired patrol sent away")
		end
	end
	for car, officer in ours do
		if mission and car ~= busy then
			retire(car, "a mission is on")
		elseif car ~= busy and car ~= other_cop then
			if not valid(car) or not valid(officer) then
				let_go(car, "gone")
			elseif distance(car, me) > LET_GO_M then
				let_go(car, string.format("%.0f m away", distance(car, me)))
			else
				local ok_dead, dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", officer)
				if ok_dead and dead == true then
					let_go(car, "officer down")
				elseif speed(car) < STOPPED_V then
					still[car] = (still[car] or 0) + dt
					if (still[car] :: number) >= STUCK_S then
						if nudged[car] then
							retire(car, string.format("at rest %.0f s twice", STUCK_S))
						else
							nudged[car], still[car] = true, 0
							call("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", officer, car, WANDER_V, WANDER_FLAGS, false)
							log(string.format("patrol at rest %.0f s: set driving again", STUCK_S))
						end
					end
				else
					still[car], nudged[car] = 0, nil
				end
			end
		else
			still[car] = 0
		end
	end
	spawn_wait -= dt
	local m = making
	if mission and m ~= nil then
		give_up("a mission is on")
		return
	end
	if m == nil then
		if PATROLS == 0 or mission or no_spawn ~= nil or spawn_wait > 0 or on_duty or count_ours() >= PATROLS or wanted_level(me) > 0 then
			return
		end
		spawn_wait = SPAWN_EVERY_S
		local a = math.random() * 2 * math.pi
		local r = SPAWN_MIN_M + math.random() * (SPAWN_MAX_M - SPAWN_MIN_M)
		local x, y, z, h = road_near((px :: number) + math.cos(a) * r, (py :: number) + math.sin(a) * r, pz :: number)
		if x == nil or math.sqrt(((x :: number) - (px :: number)) ^ 2 + ((y :: number) - (py :: number)) ^ 2) < SPAWN_MIN_M * 0.7 then
			return -- no road out there, or too near you: another try later
		end
		if point_on_screen(x :: number, y :: number, (z :: number) + 1.0) then
			return -- you'd see it appear: another try later (2026-12-17 player report)
		end
		local ag, how = agency_at(x :: number, y :: number, z :: number)
		local model = ag.officers[math.random(#ag.officers)]
		log(string.format("new patrol: %s police (%s)", ag.name, how))
		call("STREAMING::REQUEST_MODEL", "u64->", ag.car)
		call("STREAMING::REQUEST_MODEL", "u64->", model)
		making = { step = "load", polls = 0, x = x :: number, y = y :: number, z = (z :: number) + 0.5, h = h :: number,
			model = model, agency = ag, car_set = { [string.upper(ag.car)] = true }, before = {}, car = nil, asked = false }
		return
	end
	m.polls += 1
	if m.step == "load" then
		local ok_c, car_ok = call("STREAMING::HAS_MODEL_LOADED", "u64->b", m.agency.car)
		local ok_p, ped_ok = call("STREAMING::HAS_MODEL_LOADED", "u64->b", m.model)
		if ok_c and car_ok == true and ok_p and ped_ok == true then
			m.before = near_models(VEHICLES, m.x, m.y, m.z, m.car_set)
			local ok, r = call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", m.agency.car, m.x, m.y, m.z, m.h)
			if not ok then
				no_spawn = "this VISE has no VISE::_CREATE_VEHICLE"
				give_up(no_spawn :: string)
			elseif r == 1 then
				m.step, m.polls = "car", 0
			elseif r ~= 0 then
				give_up("the game didn't take the car (" .. tostring(r) .. ")")
			end
		elseif m.polls > MAKE_POLLS then
			give_up("the models didn't load")
		end
	elseif m.step == "car" then
		for car in near_models(VEHICLES, m.x, m.y, m.z, m.car_set) do
			if not m.before[car] then
				m.car = car
				call("VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", car, m.agency.preset)
				if m.agency.look ~= nil then
					start_look(car, m.agency.look :: { number })
				end
				call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", car, true, true, false)
				m.before = {}
				for _, kind in (if ped_kind ~= nil then { ped_kind } else { 1, 2, 3 }) do
					for e, model in near_models(kind, m.x, m.y, m.z, OFFICER_SET) do
						m.before[e] = model
					end
				end
				m.step, m.polls = "officer", 0
				return
			end
		end
		if m.polls > MAKE_POLLS then
			give_up("the car didn't appear")
		end
	elseif m.step == "officer" then
		local car = m.car :: string
		if not valid(car) then
			give_up("the car is gone")
			return
		end
		if not m.asked then
			m.asked = true
			local ok = call("VISE::_CREATE_PED", "u64,v3,f32->i32", m.model, m.x + math.cos(m.h) * 2.5, m.y + math.sin(m.h) * 2.5, m.z, m.h)
			if not ok then
				no_spawn = "this VISE has no VISE::_CREATE_PED"
				give_up(no_spawn :: string)
			end
			return
		end
		for _, kind in (if ped_kind ~= nil then { ped_kind } else { 1, 2, 3 }) do
			for ped in near_models(kind, m.x, m.y, m.z, OFFICER_SET) do
				if not m.before[ped] then
					if ped_kind == nil then
						ped_kind = kind
						log("people are entity type " .. kind)
					end
					call("ENTITY::RESET_ENTITY_ALPHA", "h->", ped)
					call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
					call("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", ped, 255, false)
					call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, car, -1)
					call("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", ped, car, WANDER_V, WANDER_FLAGS, false)
					call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", m.agency.car)
					call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", m.model)
					ours[car] = ped
					making = nil
					log(string.format("patrol on the road %.0f m from you (%d of %d)", distance(car, me), count_ours(), PATROLS))
					return
				end
			end
		end
		if m.polls > MAKE_POLLS then
			give_up("the officer didn't appear")
		end
	end
end

-- Other drivers pulled over ----------------------------------------------

type Other = { cop: Cop, car: string, driver: string, state: string, t: number }
local other: Other? = nil
local other_wait = OTHER_FIRST_S
local other_look = 0

local function drive_to(driver: string, car: string, x: number, y: number, z: number, v: number, stop_m: number)
	call("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u32,i32,f32,f32->", driver, car, x, y, z, v, 0, 0,
		PARK_FLAGS, stop_m, PARK_CLOSE_M + 10)
end

local function end_other(why: string)
	local o = other
	if o == nil then
		return
	end
	other, other_cop = nil, nil
	release(o.cop)
	if valid(o.car) then
		call("VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT", "h->", o.car)
	end
	if valid(o.driver) then
		call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", o.driver, false)
		if valid(o.car) then
			call("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", o.driver, o.car, WANDER_V, WANDER_FLAGS, false)
		end
	end
	other_wait = OTHERS_EVERY
	log("other driver's stop over: " .. why)
end

-- A driver speeding ahead of a police car near you, going its way; nil when
-- there is none, or the police let this one go.
local function find_other(me: string, mine: string?): Other?
	local x, y, z = position(me)
	if x == nil then
		return nil
	end
	local player_cop = if cop ~= nil then (cop :: Cop).car elseif pending ~= nil then (pending :: Pending).cop.car else nil
	for _, pcar in cars_near(x :: number, y :: number, z :: number, OTHER_NEAR_M) do
		if pcar ~= mine and pcar ~= player_cop and is_police_car(pcar) and speed(pcar) > 3 then
			local pd = driver_of(pcar)
			local ph = heading(pcar)
			local cx, cy, cz = position(pcar)
			local fx, fy = forward(pcar)
			if pd ~= nil and pd ~= me and ph ~= nil and cx ~= nil and fx ~= nil then
				for _, car in cars_near(cx :: number, cy :: number, cz :: number, OTHER_SEE_M) do
					if car ~= pcar and car ~= mine and not is_police_car(car) then
						local d = driver_of(car)
						local h = heading(car)
						local ox, oy = position(car)
						if d ~= nil and d ~= me and h ~= nil and ox ~= nil and angle_between(h :: number, ph :: number) < 30 then
							local ahead = ((ox :: number) - (cx :: number)) * (fx :: number) + ((oy :: number) - (cy :: number)) * (fy :: number)
							local ok, limit = call("VEHICLE::_GET_SEGMENT_SPEED_LIMIT_FOR_VEHICLE", "h,b->f32", car, false)
							local v = speed(car)
							if ahead > 6 and ok and type(limit) == "number" and limit >= 2 and limit <= 60 and v > limit + OTHER_SLACK then
								if math.random() >= OTHER_CHANCE then
									other_wait = OTHERS_EVERY / 3 -- let go this time
									return nil
								end
								log(string.format("police pull over another driver: %s in a %s zone, %.0f m from you",
									say_speed(v), say_speed(limit), distance(car, me)))
								return { cop = { car = pcar, driver = pd :: string }, car = car, driver = d :: string, state = "follow", t = 0 }
							end
						end
					end
				end
			end
		end
	end
	return nil
end

local function set_other(o: Other, s: string)
	o.state, o.t = s, 0
end

-- One step of another driver's stop a poll.
local function run_other(me: string, dt: number)
	local o = other :: Other
	o.t += dt
	local c = o.cop
	if not valid(c.car) or not valid(c.driver) or not valid(o.car) or not valid(o.driver) then
		end_other("someone is gone")
		return
	end
	local _, cop_dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", c.driver)
	local _, driver_dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", o.driver)
	if cop_dead == true or driver_dead == true then
		end_other("someone is down")
		return
	end
	if distance(o.car, me) > OTHER_FAR_M or wanted_level(me) > 0 or on_duty then
		end_other("left behind")
		return
	end
	if o.state == "follow" then
		if o.t <= dt then
			call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", c.driver, true)
			call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", o.driver, true)
			lights(c.car, true)
			call("TASK::TASK_VEHICLE_FOLLOW", "h,h,h,f32,i32,i32,b->", c.driver, c.car, o.car, FOLLOW_V, FOLLOW_FLAGS, FOLLOW_GAP_M, false)
		end
		if o.t >= 3 then
			-- The driver pulls in to the side of the road ahead.
			local x, y, z = position(o.car)
			local fx, fy = forward(o.car)
			if x == nil or fx == nil then
				end_other("lost the car")
				return
			end
			drive_to(o.driver, o.car, (x :: number) + (fx :: number) * OTHER_PULL_AHEAD_M + (fy :: number) * OTHER_PULL_SIDE_M,
				(y :: number) + (fy :: number) * OTHER_PULL_AHEAD_M - (fx :: number) * OTHER_PULL_SIDE_M, z :: number, OTHER_PULL_V, PARK_STOP_M)
			set_other(o, "pull")
		end
	elseif o.state == "pull" then
		if (o.t > 3 and speed(o.car) < STOPPED_V) or o.t > 20 then
			call("VEHICLE::_BRING_VEHICLE_TO_HALT_MS", "h,f32,i32,b,b->", o.car, 2.0, -1, false, false)
			local x, y, z = position(o.car)
			local fx, fy = forward(o.car)
			if x == nil or fx == nil then
				end_other("lost the car")
				return
			end
			drive_to(c.driver, c.car, (x :: number) - (fx :: number) * PARK_BACK_M, (y :: number) - (fy :: number) * PARK_BACK_M,
				z :: number, PARK_CLOSE_V, PARK_STOP_M)
			set_other(o, "park")
		end
	elseif o.state == "park" then
		local d = distance(c.car, o.car)
		if (d < PARK_BACK_M + PARK_THERE_M and speed(c.car) < STOPPED_V and o.t > 2) or o.t > PARK_GIVE_UP_S then
			call("VEHICLE::_BRING_VEHICLE_TO_HALT_MS", "h,f32,i32,b,b->", c.car, 2.0, -1, false, false)
			set_other(o, "halt")
		end
	elseif o.state == "halt" then
		if speed(c.car) < STOPPED_V or o.t > 8 then
			call("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", c.driver, c.car, 0, string.rep("\0", 16), 0, 0)
			set_other(o, "walk")
		end
	elseif o.state == "walk" then
		if o.t > 1.5 and o.t - dt <= 1.5 then
			call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", c.driver, o.driver, -1, 1.5, 1.0)
		end
		if (o.t > 1.5 and distance(c.driver, o.driver) < WINDOW_M + 0.5) or o.t > WALK_GIVE_UP_S then
			set_other(o, "talk")
		end
	elseif o.state == "talk" then
		if o.t > OTHER_TALK_S then
			call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", c.driver, c.car, ENTER_WARP_MS, -1, 1.0, 0)
			set_other(o, "back")
		end
	elseif o.state == "back" then
		if driver_of(c.car) == c.driver or o.t > 25 then
			end_other("done")
		end
	end
end

local function others(me: string, mine: string?, dt: number)
	if other ~= nil then
		run_other(me, dt)
		return
	end
	if OTHERS_EVERY <= 0 or on_duty or wanted_level(me) > 0 then
		return
	end
	other_wait -= dt
	other_look -= dt
	if other_wait > 0 or other_look > 0 then
		return
	end
	other_look = OTHER_LOOK_S
	local o = find_other(me, mine)
	if o ~= nil then
		other = o
		other_cop = o.cop.car
	end
end

-- Missions (2026-12-17 player reports: police turned up in one, and a drone in
-- another got speeding lines): nothing is watched and no patrols are kept.
local mission_on, mission_look = false, 0
local function on_mission(dt: number): boolean
	mission_look -= dt
	if mission_look > 0 then
		return mission_on
	end
	mission_look = MISSION_LOOK_S
	local ok, yes = call("VISE::_IS_MISSION_ACTIVE", "->b")
	local now = ok and yes == true
	if now ~= mission_on then
		mission_on = now
		log(if now then "a mission is on: resting until it's over" else "the mission is over: watching again")
	end
	return mission_on
end

local function tick(dt: number)
	if cooldown > 0 then
		cooldown -= dt
	end
	state_t += dt
	local ok_me, me = call("PLAYER::PLAYER_PED_ID", "->h")
	if not ok_me or not valid(me) then
		return
	end
	last_me = me
	local mission = on_mission(dt)
	if mission then
		if cop ~= nil then
			release(cop :: Cop)
			finish("a mission started")
		end
		pending, offences, speeding_for, waiting = nil, {}, 0, {}
		end_other("a mission started")
	end
	patrols(me, dt, if cop ~= nil then (cop :: Cop).car else nil, mission)
	if mission then
		return
	end
	local a = after
	if a ~= nil then
		a.t += dt
		if a.t >= a.told + 10 then
			a.told += 10
			log(string.format("%ds after the stop: its police car %.0f m from you; %s", a.told,
				distance(a.cop.car, me), police_near(me)))
			if a.told >= 30 then
				after = nil
			end
		end
	end
	local ok_car, mine = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
	local driving = ok_car and valid(mine) and driver_of(mine) == me
	others(me, if ok_car and valid(mine) then mine else nil, dt)

	if state == "watch" then
		if not driving or on_duty or cooldown > 0 or is_police_car(mine) or wanted_level(me) > 0 then
			speeding_for, waiting = 0, {}
			return
		end
		local sped = WATCH_SPEED and check_speed(mine, dt)
		local ran = WATCH_RED and check_red(me, mine)
		if sped or ran then
			local c = if pending ~= nil then (pending :: Pending).cop else watching_cop(me, mine)
			if c ~= nil then
				if sped and EXTREME > 0 and worst_over >= EXTREME then
					pending = nil
					make_wanted(me, "Police saw you at " .. say_speed(worst_speed) .. ".")
					finish("far too fast")
					return
				end
				if ran then
					add("red", "Running a red light", RED_FINE)
				end
				if sped then
					add("speed", "Speeding: " .. say_speed(worst_speed) .. " in a " .. say_speed(worst_limit) .. " zone", speeding_fine(worst_over))
				end
				if pending == nil then
					pending = { cop = c, t = 0 }
					log(string.format("seen by police %.0f m away (%s); they wait until you've passed them", distance(c.car, me),
						if ours[c.car] ~= nil then "one of our patrols" else "the game's own"))
				end
			end
		end
		-- Seen: the police car lights you up once you've passed it (it's behind you).
		local p = pending
		if p == nil then
			return
		end
		p.t += dt
		local pc = p.cop
		if not valid(pc.car) or driver_of(pc.car) ~= pc.driver then
			pending, offences = nil, {}
			log("the police car that saw you is gone")
			return
		end
		local d = distance(pc.car, me)
		if p.t > PENDING_S or d > SEE_M * 2 then
			pending, offences = nil, {}
			log(string.format("the police lost you (%.0f m away after %.0f s)", d, p.t))
			return
		end
		local x, y = position(mine)
		local fx, fy = forward(mine)
		local cx, cy = position(pc.car)
		if x ~= nil and fx ~= nil and cx ~= nil then
			local ahead = ((cx :: number) - (x :: number)) * (fx :: number) + ((cy :: number) - (y :: number)) * (fy :: number)
			if ahead < -BEHIND_M then
				pending = nil
				start_stop(me, mine, pc)
			end
		end
		return
	end

	local c = cop :: Cop
	if not valid(c.car) or not valid(c.driver) then
		finish("the police car is gone")
		return
	end
	local ok_dead, dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", c.driver)
	if ok_dead and dead == true then
		finish("the officer is down")
		return
	end
	-- What the officer and the game are doing, for the log (live 2026-12-16: shots during a stop).
	local _, fighting = call("PED::IS_PED_IN_COMBAT", "h,h->b", c.driver, me)
	local _, shooting = call("PED::IS_PED_SHOOTING", "h->b", c.driver)
	local hit = false
	if driving then
		local _, h1 = call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", mine, c.car, true, true)
		local _, h2 = call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", c.car, mine, true, true)
		hit = h1 == true or h2 == true
	end
	local what = string.format("officer fighting you %s, shooting %s, your cars hit %s", tostring(fighting), tostring(shooting), tostring(hit))
	if (fighting == true or shooting == true) and not told_fight then
		told_fight = true
		log("the officer turned on you (" .. state .. "): " .. what .. "; wanted " .. wanted_level(me))
	end
	law_quiet(me, true)
	-- The game made you wanted itself: its police take over, the stop is over.
	local level = wanted_level(me)
	if level > 0 then
		release(c)
		finish(string.format("the game made you wanted (%d) during the stop: %s", level, what))
		return
	end

	if state == "follow" then
		-- Fallen behind: more engine power until it's close again.
		local gap = distance(c.car, me)
		if boost_car == nil and gap > BOOST_FROM_M then
			boost_car = c.car
			log(string.format("the police car is %.0f m behind: more power", gap))
		elseif boost_car ~= nil and gap < BOOST_TO_M then
			boost_car = nil
		end
		-- You may get out after stopping: that's stopped too.
		local v = if driving then speed(mine) else speed(me)
		if v < STOPPED_V then
			stopped_for += dt
		else
			stopped_for = 0
		end
		if stopped_for >= STOPPED_S then
			boost_car = nil
			stop_x, stop_y = position(me)
			-- The spot: behind your car (or you, on foot), a little to the traffic side.
			local at = if driving then mine else me
			local x, y, z = position(at)
			local fx, fy = forward(at)
			if x ~= nil and fx ~= nil then
				park_x = (x :: number) - (fx :: number) * PARK_BACK_M - (fy :: number) * PARK_SIDE_M
				park_y = (y :: number) - (fy :: number) * PARK_BACK_M + (fx :: number) * PARK_SIDE_M
				park_z = z :: number
			else
				park_x, park_y, park_z = position(c.car)
			end
			park_close = false
			drive_to_spot(c, false)
			set_state("park")
		elseif distance(c.car, me) > ESCAPE_M or state_t > COMPLY_S then
			release(c)
			make_wanted(me, "You didn't stop for the police.")
			finish("drove off")
		end
		return
	end

	-- From here you've stopped: driving away is driving off.
	local x, y = position(me)
	local moved = if x ~= nil then math.sqrt(((x :: number) - stop_x) ^ 2 + ((y :: number) - stop_y) ^ 2) else 0
	if moved > DRIVE_OFF_M and (state == "ticket" or state == "leave") then
		-- The ticket is written: you may drive on while the officer walks back.
		release(c)
		finish("ticket written, you drove on")
		return
	end
	if moved > DRIVE_OFF_M then
		log(string.format("you moved %.0f m from where you stopped (%s, %.1f m/s); %s",
			moved, if driving then "in the car" else "on foot", if driving then speed(mine) else speed(me), what))
		release(c)
		make_wanted(me, "You drove off during a traffic stop.")
		finish("drove off during the stop")
		return
	end

	if state == "park" then
		local x, y = position(c.car)
		local d = if x ~= nil then math.sqrt(((x :: number) - park_x) ^ 2 + ((y :: number) - park_y) ^ 2) else 0
		if not park_close and d < PARK_CLOSE_M then
			park_close = true
			drive_to_spot(c, true)
		end
		-- There, or nearly there and not getting any nearer, or this has taken too long.
		if d < PARK_THERE_M or (d < PARK_NEAR_M and state_t > 3 and speed(c.car) < STOPPED_V) or state_t > PARK_GIVE_UP_S then
			log(string.format("police car parked %.1f m from its spot, %.0f m from you", d, distance(c.car, me)))
			call("VEHICLE::_BRING_VEHICLE_TO_HALT_MS", "h,f32,i32,b,b->", c.car, 2.0, -1, false, false)
			set_state("halt")
		end
	elseif state == "halt" then
		if speed(c.car) < STOPPED_V or state_t > 8 then
			call("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", c.driver, c.car, 0, string.rep("\0", 16), 0, 0)
			set_state("walk")
		end
	elseif state == "walk" then
		if state_t > 1.5 and state_t - dt <= 1.5 then
			call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", c.driver, me, -1, 1.5, 1.0)
		end
		if (state_t > 1.5 and distance(c.driver, me) < WINDOW_M) or state_t > WALK_GIVE_UP_S then
			local total, lines = 0, {}
			for _, o in offences do
				total += o.fine
				table.insert(lines, o.what .. " ($" .. o.fine .. ")")
			end
			log("ticket $" .. total .. ": " .. table.concat(lines, ", "))
			notice("big", "TICKET $" .. total, table.concat(lines, ", ") .. "." .. pay(total), 7)
			set_state("ticket")
		end
	elseif state == "ticket" then
		if state_t > TICKET_S then
			call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", c.driver, c.car, ENTER_WARP_MS, -1, 1.0, 0)
			set_state("leave")
		end
	elseif state == "leave" then
		if driver_of(c.car) == c.driver or state_t > 25 then
			release(c)
			finish("ticket written")
		end
	end
end

vise.on_tick(function(dt: number)
	if not vise.native.available() then
		return
	end
	-- Engine power is raised a frame at a time.
	local b = boost_car
	if b ~= nil then
		if valid(b) then
			call("VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE", "h,f32->", b, BOOST)
		else
			boost_car = nil
		end
	end
	since_poll += dt
	if since_poll < POLL_S then
		return
	end
	local step = since_poll
	since_poll = 0
	tick(step)
end)

vise.on_unload(function(why: string)
	if cop ~= nil and why ~= "shutdown" then
		release(cop :: Cop)
	end
	if why ~= "shutdown" then
		law_quiet(nil, false)
		end_other("script unloaded")
	end
end)

log(string.format("watching for%s%s; police see %d m; drive off = wanted %d",
	if WATCH_SPEED then " speeding (slack " .. math.floor(SLACK * MPH + 0.5) .. " mph)" else "",
	if WATCH_RED then " red lights" else "", SEE_M, WANTED) .. "; extra patrols " .. PATROLS)
