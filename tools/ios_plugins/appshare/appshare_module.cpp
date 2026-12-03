#include "appshare_module.h"

#include "core/config/engine.h"

#include "appshare.h"

AppShare *appshare;

void register_appshare_types() {
	appshare = memnew(AppShare);
	Engine::get_singleton()->add_singleton(Engine::Singleton("AppShare", appshare));
}

void unregister_appshare_types() {
	if (appshare) {
		memdelete(appshare);
	}
}
