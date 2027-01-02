extends RefCounted

## gs-trail's API level; the bump rule is on GSAddonApi in gs-core.

# 1: GSTrailDef, GSTrailRegistry, GSTrailEquip, GSTrailUpload, GSTrailRibbon, GSTrailEmitter, GSTrailConfig.
# 2: GSTrailWorkbench, GSTrailMessage, GSTrailRelay, GSTrailClient (moved here from gs-workbench and gs-game).
# 3: GSTrailEnvelope, GSTrailBackend (Stub, Http), the store UI (GSTrailScreen, GSTrailUploadPanel, GSTrailPreview, GSTrailFilePick, GSTrailKit, GSTrailMenu), relay receive/allows, client receive/apply_missing.
# 4: GSTrailBackend.server_catalog and set_equipped; GSTrailBackendHttp follows the site's /api/app/v1/trails and /api/integration/v1/trails routes.
# 5: catalog trails (GSTrailDef.image_url, sha256, wire; GSTrailRegistry.add_remote, set_catalog, is_remote, has_image, set_image; the envelope's def; GSTrailClient.image_fn, emitter_of), GSTrailEmitter2D, GSTrailConfig.teleport_distance.
# 6: GSTrailNative; GSTrailEmitter and GSTrailEmitter2D draw through GameSpice Sim where it is present. Needs gs-core API 68.
# 7: the emitters run on GameSpice Sim only: GSTrailNative.enabled, ribbon_for and the emitters' HOOKS, _rebuild and _in_range are gone (GSTrailNative.ribbon instead).
# 8: GSTrailRelay.request, request_burst, request_refill_sec; GSTrailRegistry.replace.
const LEVEL := 8
const OLDEST := 7
