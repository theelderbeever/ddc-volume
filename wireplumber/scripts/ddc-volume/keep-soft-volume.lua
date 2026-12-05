-- ddc-volume: make the monitor's HDMI/DP output behave like a device with a
-- hardware volume control, where the "hardware" is the monitor's speaker volume
-- set over DDC/CI.
--
-- PipeWire keeps two volumes per node:
--   channelVolumes - what users see and change (tray, volume keys, OSD, apps)
--   softVolumes    - the attenuation PipeWire actually applies to the audio
-- For outputs without a hardware mixer (like HDMI) PipeWire sets both to the
-- same value. This hook resets softVolumes to 1.0 after every change, so audio
-- leaves the PC at full level, while ddc-volume.service applies the visible
-- volume on the monitor itself.
--
-- Mute is left alone: it stays instant software mute.

cutils = require ("common-utils")
log = Log.open_topic ("s-ddc-volume")

-- Every output on the GPU's HDMI/DP audio device (any profile)
local TARGET_GLOB = "alsa_output.pci-0000_01_00.1.*"

SimpleEventHook {
  name = "ddc-volume/keep-soft-volume",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "node-params-changed" },
      Constraint { "event.subject.param-id", "=", "Props" },
      Constraint { "node.name", "matches", TARGET_GLOB },
    },
  },
  execute = function (event)
    local node = event:get_subject ()
    for p in node:iterate_params ("Props") do
      local props = cutils.parseParam (p, "Props")
      if props and props.softVolumes and #props.softVolumes > 0 then
        local needs_reset = false
        for _, v in ipairs (props.softVolumes) do
          if math.abs (v - 1.0) > 0.0001 then needs_reset = true end
        end
        if needs_reset then
          local vols = { "Spa:Float" }
          for i = 1, #props.softVolumes do vols [i + 1] = 1.0 end
          log:info (node, "visible volume changed; keeping software volume at 1.0 for "
              .. tostring (node.properties ["node.name"]))
          node:set_param ("Props", Pod.Object {
            "Spa:Pod:Object:Param:Props", "Props",
            softVolumes = Pod.Array (vols),
          })
        end
        return
      end
    end
  end
}:register ()
