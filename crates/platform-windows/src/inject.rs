use std::mem::size_of;

use input::{
    DeliveryFailureReason, DeliveryMethod, DeliveryRequest, DeliveryResult, UserVisibleStatus,
};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    INPUT, INPUT_0, INPUT_KEYBOARD, KEYBD_EVENT_FLAGS, KEYBDINPUT, KEYEVENTF_KEYUP,
    KEYEVENTF_UNICODE, SendInput, VIRTUAL_KEY,
};
use windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct UnicodeKeyStroke {
    scan_code: u16,
    key_up: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum UnicodeInjectionFailure {
    TargetUnavailable,
    InjectionRejected,
    InternalError,
}

pub(crate) fn unicode_path(request: &DeliveryRequest) -> DeliveryResult {
    unicode_path_with_api(request, &Win32UnicodeInputApi)
}

fn unicode_path_with_api(request: &DeliveryRequest, api: &dyn UnicodeInputApi) -> DeliveryResult {
    let strokes = unicode_key_strokes(&request.text);
    if strokes.is_empty() {
        return DeliveryResult::delivered(request.request_id, DeliveryMethod::Unicode);
    }

    if let Err(failure) = api.ensure_target() {
        return map_failure(request, failure);
    }

    match api.send_strokes(&strokes) {
        Ok(()) => DeliveryResult::delivered(request.request_id, DeliveryMethod::Unicode),
        Err(failure) => map_failure(request, failure),
    }
}

fn map_failure(request: &DeliveryRequest, failure: UnicodeInjectionFailure) -> DeliveryResult {
    match failure {
        UnicodeInjectionFailure::TargetUnavailable => DeliveryResult::failure(
            request.request_id,
            DeliveryFailureReason::TargetUnavailable,
            UserVisibleStatus::LimitedTarget,
        ),
        UnicodeInjectionFailure::InjectionRejected => DeliveryResult::failure(
            request.request_id,
            DeliveryFailureReason::InjectionRejected,
            UserVisibleStatus::LimitedTarget,
        ),
        UnicodeInjectionFailure::InternalError => DeliveryResult::failure(
            request.request_id,
            DeliveryFailureReason::InternalError,
            UserVisibleStatus::Failed,
        ),
    }
}

fn unicode_key_strokes(text: &str) -> Vec<UnicodeKeyStroke> {
    let mut strokes = Vec::with_capacity(text.len().saturating_mul(2));
    for unit in text.encode_utf16() {
        strokes.push(UnicodeKeyStroke {
            scan_code: unit,
            key_up: false,
        });
        strokes.push(UnicodeKeyStroke {
            scan_code: unit,
            key_up: true,
        });
    }
    strokes
}

trait UnicodeInputApi: Send + Sync {
    fn ensure_target(&self) -> Result<(), UnicodeInjectionFailure>;

    fn send_strokes(&self, strokes: &[UnicodeKeyStroke]) -> Result<(), UnicodeInjectionFailure>;
}

struct Win32UnicodeInputApi;

impl UnicodeInputApi for Win32UnicodeInputApi {
    fn ensure_target(&self) -> Result<(), UnicodeInjectionFailure> {
        let hwnd = unsafe { GetForegroundWindow() };
        if hwnd.0.is_null() {
            return Err(UnicodeInjectionFailure::TargetUnavailable);
        }

        Ok(())
    }

    fn send_strokes(&self, strokes: &[UnicodeKeyStroke]) -> Result<(), UnicodeInjectionFailure> {
        let inputs = build_win32_inputs(strokes);
        let sent = unsafe {
            SendInput(
                &inputs,
                i32::try_from(size_of::<INPUT>()).expect("INPUT size should fit in i32"),
            )
        };

        if usize::try_from(sent).ok() == Some(inputs.len()) {
            return Ok(());
        }

        if sent == 0 {
            return Err(UnicodeInjectionFailure::InjectionRejected);
        }

        Err(UnicodeInjectionFailure::InternalError)
    }
}

fn build_win32_inputs(strokes: &[UnicodeKeyStroke]) -> Vec<INPUT> {
    strokes
        .iter()
        .map(|stroke| INPUT {
            r#type: INPUT_KEYBOARD,
            Anonymous: INPUT_0 {
                ki: KEYBDINPUT {
                    wVk: VIRTUAL_KEY(0),
                    wScan: stroke.scan_code,
                    dwFlags: if stroke.key_up {
                        KEYBD_EVENT_FLAGS(KEYEVENTF_UNICODE.0 | KEYEVENTF_KEYUP.0)
                    } else {
                        KEYEVENTF_UNICODE
                    },
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;

    use protocol::{CanonicalUuid, DeliveryMode, DeliveryTarget};

    use super::{
        UnicodeInjectionFailure, UnicodeInputApi, UnicodeKeyStroke, unicode_key_strokes,
        unicode_path_with_api,
    };

    #[derive(Debug)]
    struct RecordingUnicodeInputApi {
        target_result: Result<(), UnicodeInjectionFailure>,
        send_result: Result<(), UnicodeInjectionFailure>,
        strokes: Mutex<Vec<UnicodeKeyStroke>>,
    }

    impl RecordingUnicodeInputApi {
        fn succeed() -> Self {
            Self {
                target_result: Ok(()),
                send_result: Ok(()),
                strokes: Mutex::new(Vec::new()),
            }
        }

        fn blocked() -> Self {
            Self {
                target_result: Ok(()),
                send_result: Err(UnicodeInjectionFailure::InjectionRejected),
                strokes: Mutex::new(Vec::new()),
            }
        }

        fn unavailable() -> Self {
            Self {
                target_result: Err(UnicodeInjectionFailure::TargetUnavailable),
                send_result: Ok(()),
                strokes: Mutex::new(Vec::new()),
            }
        }
    }

    impl UnicodeInputApi for RecordingUnicodeInputApi {
        fn ensure_target(&self) -> Result<(), UnicodeInjectionFailure> {
            self.target_result
        }

        fn send_strokes(
            &self,
            strokes: &[UnicodeKeyStroke],
        ) -> Result<(), UnicodeInjectionFailure> {
            self.strokes.lock().unwrap().extend_from_slice(strokes);
            self.send_result
        }
    }

    #[test]
    fn success_path_reports_unicode_and_keeps_utf16_shape() {
        let request = sample_request("A🙂");
        let api = RecordingUnicodeInputApi::succeed();

        let result = unicode_path_with_api(&request, &api);

        assert_eq!(result.success_method, Some(input::DeliveryMethod::Unicode));
        assert_eq!(result.fail_reason, None);
        assert_eq!(
            result.user_visible_status,
            input::UserVisibleStatus::Delivered
        );
        assert_eq!(
            *api.strokes.lock().unwrap(),
            vec![
                UnicodeKeyStroke {
                    scan_code: 0x0041,
                    key_up: false,
                },
                UnicodeKeyStroke {
                    scan_code: 0x0041,
                    key_up: true,
                },
                UnicodeKeyStroke {
                    scan_code: 0xD83D,
                    key_up: false,
                },
                UnicodeKeyStroke {
                    scan_code: 0xD83D,
                    key_up: true,
                },
                UnicodeKeyStroke {
                    scan_code: 0xDE42,
                    key_up: false,
                },
                UnicodeKeyStroke {
                    scan_code: 0xDE42,
                    key_up: true,
                },
            ]
        );
    }

    #[test]
    fn blocked_unicode_path_stays_boundary_aware() {
        let request = sample_request("blocked");
        let api = RecordingUnicodeInputApi::blocked();

        let result = unicode_path_with_api(&request, &api);

        assert_eq!(
            result.fail_reason,
            Some(input::DeliveryFailureReason::InjectionRejected)
        );
        assert_eq!(
            result.user_visible_status,
            input::UserVisibleStatus::LimitedTarget
        );
    }

    #[test]
    fn missing_foreground_target_reports_target_unavailable() {
        let request = sample_request("focus");
        let api = RecordingUnicodeInputApi::unavailable();

        let result = unicode_path_with_api(&request, &api);

        assert_eq!(
            result.fail_reason,
            Some(input::DeliveryFailureReason::TargetUnavailable)
        );
        assert_eq!(
            result.user_visible_status,
            input::UserVisibleStatus::LimitedTarget
        );
        assert!(api.strokes.lock().unwrap().is_empty());
    }

    #[test]
    fn unicode_key_strokes_emits_keydown_and_keyup_for_each_utf16_unit() {
        assert_eq!(
            unicode_key_strokes("Hi"),
            vec![
                UnicodeKeyStroke {
                    scan_code: 0x0048,
                    key_up: false,
                },
                UnicodeKeyStroke {
                    scan_code: 0x0048,
                    key_up: true,
                },
                UnicodeKeyStroke {
                    scan_code: 0x0069,
                    key_up: false,
                },
                UnicodeKeyStroke {
                    scan_code: 0x0069,
                    key_up: true,
                },
            ]
        );
    }

    fn sample_request(text: &str) -> input::DeliveryRequest {
        input::DeliveryRequest {
            request_id: CanonicalUuid::parse_str("11111111-1111-1111-1111-111111111111").unwrap(),
            text: text.to_owned(),
            protocol_mode: DeliveryMode::Commit,
            target: DeliveryTarget::Focused,
            desktop_mode: input::DesktopDeliveryMode::Automatic,
        }
    }
}
