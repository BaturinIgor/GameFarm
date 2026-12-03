#include "hh_analytics.h"

#import <Foundation/Foundation.h>
#include <TargetConditionals.h>

// Методы Firebase, которые зовём через рантайм: так плагину не нужны заголовки SDK.
@protocol HHFIROptions
- (instancetype)initWithContentsOfFile:(NSString *)plistPath;
@end

@protocol HHFIRApp
+ (void)configureWithOptions:(id)options;
+ (id)defaultApp;
@end

@protocol HHFIRAnalytics
+ (void)logEventWithName:(NSString *)name parameters:(NSDictionary<NSString *, id> *)parameters;
+ (void)setUserPropertyString:(NSString *)value forName:(NSString *)name;
+ (void)setAnalyticsCollectionEnabled:(BOOL)analyticsCollectionEnabled;
+ (void)resetAnalyticsData;
@end

static NSString *to_ns(const String &p_text) {
	return [NSString stringWithUTF8String:p_text.utf8().get_data()];
}

static Class<HHFIRAnalytics> analytics_class() {
	return (Class<HHFIRAnalytics>)NSClassFromString(@"FIRAnalytics");
}

// Версия из App Store: чек не из песочницы. В TestFlight и при установке из Xcode чек называется sandboxReceipt,
// у сборки для SideStore чека нет вовсе.
static bool is_app_store_install() {
#if TARGET_OS_SIMULATOR
	return false;
#else
	NSURL *receipt = [[NSBundle mainBundle] appStoreReceiptURL];
	if (receipt == nil) {
		return false;
	}
	return ![[receipt lastPathComponent] isEqualToString:@"sandboxReceipt"];
#endif
}

bool HHAnalytics::configure() {
	if (configured) {
		return true;
	}
	if (!is_app_store_install()) {
		return false;
	}
	NSString *path = [[NSBundle mainBundle] pathForResource:@"GoogleService-Info" ofType:@"plist"];
	Class options_class = NSClassFromString(@"FIROptions");
	Class<HHFIRApp> app_class = (Class<HHFIRApp>)NSClassFromString(@"FIRApp");
	if (path == nil || options_class == nil || app_class == nil || analytics_class() == nil) {
		return false;
	}
	// Испорченный plist уронил бы приложение в configure, а так просто нет статистики
	id options = [(id<HHFIROptions>)[options_class alloc] initWithContentsOfFile:path];
	if (options == nil) {
		return false;
	}
	if ([app_class defaultApp] == nil) {
		[app_class configureWithOptions:options];
	}
	configured = [app_class defaultApp] != nil;
	return configured;
}

bool HHAnalytics::is_configured() const {
	return configured;
}

void HHAnalytics::set_enabled(bool p_enabled) {
	if (configured) {
		[analytics_class() setAnalyticsCollectionEnabled:p_enabled];
	}
}

void HHAnalytics::log_event(String p_name, Dictionary p_params) {
	if (!configured) {
		return;
	}
	NSMutableDictionary<NSString *, id> *params = [NSMutableDictionary dictionary];
	Array keys = p_params.keys();
	for (int i = 0; i < keys.size(); i++) {
		String key = keys[i];
		Variant value = p_params[keys[i]];
		switch (value.get_type()) {
			case Variant::BOOL:
				params[to_ns(key)] = @((bool)value ? 1 : 0);
				break;
			case Variant::INT:
				params[to_ns(key)] = @((long long)(int64_t)value);
				break;
			case Variant::FLOAT:
				params[to_ns(key)] = @((double)value);
				break;
			case Variant::STRING:
			case Variant::STRING_NAME:
				params[to_ns(key)] = to_ns(String(value));
				break;
			default:
				// другие типы не отправляем: их текстовое описание могло бы унести лишнее
				break;
		}
	}
	[analytics_class() logEventWithName:to_ns(p_name) parameters:params];
}

void HHAnalytics::set_user_property(String p_name, String p_value) {
	if (configured) {
		[analytics_class() setUserPropertyString:to_ns(p_value) forName:to_ns(p_name)];
	}
}

void HHAnalytics::reset() {
	if (configured) {
		[analytics_class() resetAnalyticsData];
	}
}

void HHAnalytics::_bind_methods() {
	ClassDB::bind_method(D_METHOD("configure"), &HHAnalytics::configure);
	ClassDB::bind_method(D_METHOD("is_configured"), &HHAnalytics::is_configured);
	ClassDB::bind_method(D_METHOD("set_enabled", "enabled"), &HHAnalytics::set_enabled);
	ClassDB::bind_method(D_METHOD("log_event", "name", "params"), &HHAnalytics::log_event);
	ClassDB::bind_method(D_METHOD("set_user_property", "name", "value"), &HHAnalytics::set_user_property);
	ClassDB::bind_method(D_METHOD("reset"), &HHAnalytics::reset);
}
