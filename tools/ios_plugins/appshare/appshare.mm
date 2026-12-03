#include "appshare.h"

#import <Foundation/Foundation.h>
#import <StoreKit/StoreKit.h>
#import <UIKit/UIKit.h>

AppShare *AppShare::instance = NULL;

void AppShare::_bind_methods() {
	ClassDB::bind_method(D_METHOD("request_review"), &AppShare::request_review);
	ClassDB::bind_method(D_METHOD("share", "text", "url", "image_path"), &AppShare::share);
}

static NSString *ns(const String &s) {
	return [NSString stringWithUTF8String:s.utf8().get_data()];
}

// Активная сцена окна: в ней показываем окно оценки и меню.
static UIWindowScene *active_scene() {
	for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
		if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) {
			return (UIWindowScene *)scene;
		}
	}
	return nil;
}

// Верхний контроллер, поверх которого можно показать меню.
static UIViewController *top_controller() {
	UIWindowScene *scene = active_scene();
	UIWindow *window = nil;
	if (scene != nil) {
		for (UIWindow *w in scene.windows) {
			if (w.isKeyWindow) {
				window = w;
				break;
			}
		}
		if (window == nil) {
			window = scene.windows.firstObject;
		}
	}
	UIViewController *vc = window.rootViewController;
	while (vc.presentedViewController != nil) {
		vc = vc.presentedViewController;
	}
	return vc;
}

void AppShare::request_review() {
	dispatch_async(dispatch_get_main_queue(), ^{
		UIWindowScene *scene = active_scene();
		if (scene != nil) {
			[SKStoreReviewController requestReviewInScene:scene];
		}
	});
}

void AppShare::share(String p_text, String p_url, String p_image_path) {
	NSString *text = ns(p_text);
	NSString *url = ns(p_url);
	NSString *image_path = ns(p_image_path);
	dispatch_async(dispatch_get_main_queue(), ^{
		UIViewController *vc = top_controller();
		if (vc == nil) {
			return;
		}
		NSMutableArray *items = [NSMutableArray array];
		if (image_path.length > 0) {
			UIImage *image = [UIImage imageWithContentsOfFile:image_path];
			if (image != nil) {
				[items addObject:image];
			}
		}
		if (text.length > 0) {
			[items addObject:text];
		}
		if (url.length > 0) {
			NSURL *link = [NSURL URLWithString:url];
			if (link != nil) {
				[items addObject:link];
			}
		}
		if (items.count == 0) {
			return;
		}
		UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
		// На iPad меню - всплывающее окно, ему нужна точка привязки
		if (sheet.popoverPresentationController != nil) {
			sheet.popoverPresentationController.sourceView = vc.view;
			sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(vc.view.bounds), CGRectGetMidY(vc.view.bounds), 1, 1);
			sheet.popoverPresentationController.permittedArrowDirections = 0;
		}
		[vc presentViewController:sheet animated:YES completion:nil];
	});
}

AppShare *AppShare::get_singleton() {
	return instance;
}

AppShare::AppShare() {
	ERR_FAIL_COND(instance != NULL);
	instance = this;
}

AppShare::~AppShare() {
	if (instance == this) {
		instance = NULL;
	}
}
