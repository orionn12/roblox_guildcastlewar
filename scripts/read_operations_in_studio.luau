-- Execute through Studio MCP execute_luau, datamodel_type = Server, while Play is running.
-- Use the published universe and enable Studio API access for persistent records.
-- temporary=true means a Studio-only fallback, never evidence of persistent saving.
local RunService = game:GetService("RunService")
assert(RunService:IsRunning() and RunService:IsServer(), "Run in the Server datamodel during Play")
local snapshot = require(game:GetService("ServerScriptService").Common.OperationsStore).snapshot(7)
assert(snapshot.ok, "Operations storage could not be read")
return game:GetService("HttpService"):JSONEncode(snapshot)
