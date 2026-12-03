// Системное окно оценки (SKStoreReviewController) и меню «Поделиться» (UIActivityViewController)
// для Harvest Hollow: плагин Godot для iOS. Собирается вместе с godot-ios-plugins
// (tools/build_ios_plugins.sh), синглтон AppShare.
#ifndef APPSHARE_H
#define APPSHARE_H

#include "core/object/class_db.h"

class AppShare : public Object {
	GDCLASS(AppShare, Object);

	static AppShare *instance;
	static void _bind_methods();

public:
	// Просит iOS показать окно оценки. Показывать ли его на самом деле, решает система (до 3 раз в год).
	void request_review();
	// Меню «Поделиться»: текст, ссылка и картинка (полный путь к PNG; пустой - без картинки).
	void share(String p_text, String p_url, String p_image_path);

	static AppShare *get_singleton();

	AppShare();
	~AppShare();
};

#endif
