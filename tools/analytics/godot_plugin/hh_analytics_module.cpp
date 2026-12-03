#include "hh_analytics_module.h"

#include "core/config/engine.h"

#include "hh_analytics.h"

static HHAnalytics *hh_analytics = nullptr;

void register_hh_analytics_types() {
	hh_analytics = memnew(HHAnalytics);
	Engine::get_singleton()->add_singleton(Engine::Singleton("HHAnalytics", hh_analytics));
}

void unregister_hh_analytics_types() {
	if (hh_analytics) {
		memdelete(hh_analytics);
		hh_analytics = nullptr;
	}
}
