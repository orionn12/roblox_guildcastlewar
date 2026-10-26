--!strict
-- 会社Q-35：日替わり/週替わり。試合終了時に自動受取、練習/放置は対象外。
local Progression = require("./Progression")
local Config = require("./Config")
local Quests = {}
export type State = {
	day: number,
	week: number,
	daily: { [string]: number },
	weekly: { [string]: number },
	claimed: { [string]: boolean },
	receipts: { string },
	pendingGold: number,
	pendingDaily: number,
	pendingWeekly: number,
	pendingId: string,
}
export type Metrics = { matches: number, contribution: number }
export type Row = { id: string, key: string, period: "daily" | "weekly", progress: number, target: number, reward: number, completed: boolean }
type Definition = { id: string, key: string, period: "daily" | "weekly", metric: "matches" | "contribution", target: number, reward: number }
local definitions: { Definition } = Config.Quests.Definitions
Quests.list = definitions
function Quests.default(timestamp: number): State
	return {
		day = Progression.dayNumber(timestamp),
		week = Progression.weekNumber(timestamp),
		daily = {},
		weekly = {},
		claimed = {},
		receipts = {},
		pendingGold = 0,
		pendingDaily = 0,
		pendingWeekly = 0,
		pendingId = "",
	}
end
local function number(value: any): number
	return if typeof(value) == "number" and value == value and math.abs(value) < math.huge then math.max(0, math.floor(value)) else 0
end
function Quests.normalize(input: any, timestamp: number): State
	local state = Quests.default(timestamp)
	if typeof(input) ~= "table" then
		return state
	end
	state.pendingGold = number(input.pendingGold)
	state.pendingDaily, state.pendingWeekly = number(input.pendingDaily), number(input.pendingWeekly)
	state.pendingId = if typeof(input.pendingId) == "string" then input.pendingId else ""
	for _, def in Quests.list do
		local same = if def.period == "daily" then input.day == state.day else input.week == state.week
		local old = input[def.period]
		if same and typeof(old) == "table" then
			state[def.period][def.id] = math.min(def.target, number(old[def.id]))
			state.claimed[def.id] = typeof(input.claimed) == "table" and input.claimed[def.id] == true
		end
	end
	if typeof(input.receipts) == "table" then
		for _, id in input.receipts do
			if typeof(id) == "string" and #id <= 160 and #state.receipts < 20 then
				table.insert(state.receipts, id)
			end
		end
	end
	return state
end
function Quests.apply(input: any, timestamp: number, matchId: string, metrics: Metrics): (State, number)
	local state = Quests.normalize(input, timestamp)
	if table.find(state.receipts, matchId) then
		return state, 0
	end
	table.insert(state.receipts, matchId)
	if #state.receipts > 20 then
		table.remove(state.receipts, 1)
	end
	local earned = 0
	for _, def in Quests.list do
		local bucket = state[def.period]
		bucket[def.id] = math.min(def.target, (bucket[def.id] or 0) + number((metrics :: any)[def.metric]))
		if bucket[def.id] >= def.target and not state.claimed[def.id] then
			state.claimed[def.id] = true
			earned += def.reward
			if def.period == "daily" then
				state.pendingDaily += 1
			else
				state.pendingWeekly += 1
			end
		end
	end
	if earned > 0 then
		state.pendingGold += earned
		state.pendingId = matchId
	end
	return state, earned
end
-- Only acknowledge the presentation. Currency is already awarded with the match result.
function Quests.acknowledge(input: any, timestamp: number, id: string): (State, boolean)
	local state = Quests.normalize(input, timestamp)
	if id == "" or id ~= state.pendingId or state.pendingGold <= 0 then
		return state, false
	end
	state.pendingGold, state.pendingDaily, state.pendingWeekly, state.pendingId = 0, 0, 0, ""
	return state, true
end
function Quests.view(input: any, timestamp: number): { Row }
	local state = Quests.normalize(input, timestamp)
	local rows: { Row } = {}
	for _, def in Quests.list do
		table.insert(rows, {
			id = def.id,
			key = def.key,
			period = def.period,
			progress = state[def.period][def.id] or 0,
			target = def.target,
			reward = def.reward,
			completed = state.claimed[def.id] == true,
		})
	end
	return rows
end
return Quests
