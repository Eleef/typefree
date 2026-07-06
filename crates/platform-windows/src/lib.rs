mod clipboard;
mod inject;

use input::{
    DeliveryRequest, DeliveryResult, DeliveryStrategy, DesktopDeliveryMode, UserVisibleStatus,
};

#[derive(Debug, Default)]
pub struct WindowsDeliveryStrategy;

impl WindowsDeliveryStrategy {
    #[must_use]
    pub const fn new() -> Self {
        Self
    }
}

impl DeliveryStrategy for WindowsDeliveryStrategy {
    fn strategy_name(&self) -> &'static str {
        "windows_delivery_strategy"
    }

    fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
        match request.desktop_mode {
            DesktopDeliveryMode::Automatic => {
                let unicode_result = inject::unicode_path(request);
                if unicode_result.user_visible_status == UserVisibleStatus::Delivered {
                    unicode_result
                } else {
                    clipboard::clipboard_fallback_path(request)
                }
            }
            DesktopDeliveryMode::ClipboardOnly => clipboard::clipboard_only_path(request),
        }
    }
}
