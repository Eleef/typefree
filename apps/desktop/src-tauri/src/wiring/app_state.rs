use std::sync::Arc;

use platform_windows::WindowsDeliveryStrategy;
use voiceinput_core::PairingService;

use super::control_server::DesktopControlServer;

pub struct DesktopAppState {
    desktop_shell: &'static str,
    pairing_service: Arc<PairingService>,
    _control_server: Option<DesktopControlServer>,
}

impl DesktopAppState {
    pub fn bootstrap() -> Result<Self, String> {
        let pairing_service = Arc::new(
            PairingService::from_environment_with_delivery_strategy(Arc::new(
                WindowsDeliveryStrategy::new(),
            ))
            .map_err(|error| error.to_string())?,
        );
        let control_server = DesktopControlServer::maybe_start(pairing_service.clone())?;

        Ok(Self {
            desktop_shell: "desktop-shell-tray-first",
            pairing_service,
            _control_server: control_server,
        })
    }

    #[must_use]
    pub fn desktop_shell(&self) -> &'static str {
        self.desktop_shell
    }

    #[must_use]
    pub fn pairing_service(&self) -> &PairingService {
        self.pairing_service.as_ref()
    }
}
