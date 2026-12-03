// Плагин Godot для iOS: Google Analytics for Firebase для GDScript (синглтон HHAnalytics).
// Firebase вызывается через рантайм Objective-C (NSClassFromString), без заголовков SDK: плагин собирается
// вместе с InAppStore (tools/build_inappstore.sh), а фреймворки Firebase подключает gdip (tools/analytics/install_firebase.sh).

#ifndef HH_ANALYTICS_H
#define HH_ANALYTICS_H

#include "core/object/class_db.h"
#include "core/variant/dictionary.h"

class HHAnalytics : public Object {
	GDCLASS(HHAnalytics, Object);

	static void _bind_methods();

	bool configured = false;

public:
	// Настраивает Firebase только в версии из App Store: есть GoogleService-Info.plist, Firebase в сборке
	// и чек не из песочницы (TestFlight и установка из Xcode не считаются). true - статистика доступна.
	bool configure();
	bool is_configured() const;
	void set_enabled(bool p_enabled);
	void log_event(String p_name, Dictionary p_params);
	void set_user_property(String p_name, String p_value);
	void reset();
};

#endif
