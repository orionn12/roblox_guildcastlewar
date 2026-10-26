--!strict
-- 行動の累計が増えた時点から一定秒間だけ、報酬対象の時間を数える。
local ActivityClock = {}
export type State = { seconds: number, at: number, activeUntil: number, observed: number }

function ActivityClock.new(at: number, observed: number): State
	return { seconds = 0, at = at, activeUntil = at, observed = observed }
end

function ActivityClock.step(s: State, at: number, observed: number, enabled: boolean, grace: number)
	local elapsed = math.max(0, at - s.at)
	if enabled then
		local covered = math.clamp(s.activeUntil - s.at, 0, elapsed)
		if observed > s.observed then
			-- 検査間隔より長い停止を後から行動時間として埋めない。
			covered = math.max(covered, math.min(elapsed, 1))
			s.activeUntil = at + grace
		end
		s.seconds += covered
	else
		s.activeUntil = at
	end
	s.at = at
	s.observed = observed
end

return ActivityClock
