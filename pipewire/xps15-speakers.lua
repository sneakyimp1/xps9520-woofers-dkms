-- Turn the speaker tuning off while the built-in sound card plays to headphones.
-- Speakers and headphones share one sink, so the filter's target can't tell them apart.
-- If the route can't be read, the tuning stays on: the speakers need it, headphones don't mind.

local DEVICE = "alsa_card.pci-0000_00_1f.3"
local FILTER = "effect_input.xps15-speakers"
local SPEAKER = "analog-output-speaker"

local cutils = require ("common-utils")
local log = Log.open_topic ("s-xps15-speakers")

local function update (source)
  local device = source:call ("get-object-manager", "device"):lookup {
    Constraint { "device.name", "=", DEVICE } }
  local filter = source:call ("get-object-manager", "node"):lookup {
    Constraint { "node.name", "=", FILTER } }
  local metadata = source:call ("get-object-manager", "metadata"):lookup {
    Constraint { "metadata.name", "=", "filters" } }
  if filter == nil or metadata == nil then
    return
  end

  local disabled = false
  if device ~= nil then
    for p in device:iterate_params ("Route") do
      local route = cutils.parseParam (p, "Route")
      if route ~= nil and route.direction == "Output" then
        disabled = route.name ~= SPEAKER
      end
    end
  end

  local id, value = filter["bound-id"], disabled and "true" or "false"
  if metadata:find (id, "filter.smart.disabled") ~= value then
    log:notice ("speaker tuning " .. (disabled and "off" or "on"))
    metadata:set (id, "filter.smart.disabled", "Spa:String:JSON", value)
  end
end

SimpleEventHook {
  name = "xps15-speakers/update",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "device-params-changed" },
      Constraint { "event.subject.param-id", "=", "Route" },
      Constraint { "device.name", "=", DEVICE, type = "pw" },
    },
    EventInterest {
      Constraint { "event.type", "=", "node-added" },
      Constraint { "node.name", "=", FILTER, type = "pw" },
    },
  },
  execute = function (event)
    update (event:get_source ())
  end
}:register ()
