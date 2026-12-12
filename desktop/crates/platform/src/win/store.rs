//! Blip Pro in the Microsoft Store: the durable add-on `blip_pro` (Windows.Services.Store).
//!
//! Only a Store (MSIX) build can talk to the Store; everything here answers "not available" for an
//! unpackaged copy. Every call blocks on WinRT operations, so callers run them on a thread of
//! their own (never the UI thread: waiting on the single-threaded UI thread can deadlock).

use windows::core::{Interface, HSTRING};
use windows::Foundation::Collections::IIterable;
use windows::Services::Store::{StoreContext, StoreProduct};
use windows::Win32::UI::Shell::IInitializeWithWindow;
use windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow;

/// The add-on's Product ID in Partner Center.
const ADDON: &str = "blip_pro";

fn err(e: windows::core::Error) -> String {
    format!("Store: {}", e.message())
}

fn context() -> Result<StoreContext, String> {
    if !super::package::is_packaged() {
        return Err("The Microsoft Store isn't available right now.".into());
    }
    super::ensure_winrt();
    let ctx = StoreContext::GetDefault().map_err(err)?;
    // A desktop app names its window as the owner of the Store's purchase dialog.
    if let Ok(init) = ctx.cast::<IInitializeWithWindow>() {
        // SAFETY: the foreground window handle is only read by the call.
        let _ = unsafe { init.Initialize(GetForegroundWindow()) };
    }
    Ok(ctx)
}

/// Whether the user's Microsoft account holds an active `blip_pro` add-on license.
pub fn owned() -> Result<bool, String> {
    let ctx = context()?;
    let license = ctx.GetAppLicenseAsync().map_err(err)?.join().map_err(err)?;
    for pair in license.AddOnLicenses().map_err(err)? {
        let l = pair.Value().map_err(err)?;
        if l.IsActive().unwrap_or(false) && l.InAppOfferToken().map_err(err)? == ADDON {
            return Ok(true);
        }
    }
    Ok(false)
}

fn product(ctx: &StoreContext) -> Result<StoreProduct, String> {
    let kinds: IIterable<HSTRING> = vec![HSTRING::from("Durable")].into();
    let result = ctx
        .GetAssociatedStoreProductsAsync(&kinds)
        .map_err(err)?
        .join()
        .map_err(err)?;
    for pair in result.Products().map_err(err)? {
        let p = pair.Value().map_err(err)?;
        if p.InAppOfferToken().map_err(err)? == ADDON {
            return Ok(p);
        }
    }
    Err("The Microsoft Store isn't available right now.".into())
}

/// The Store's formatted price for the add-on, in the user's currency. Never hardcoded.
pub fn price() -> Result<String, String> {
    let p = product(&context()?)?;
    Ok(p.Price()
        .map_err(err)?
        .FormattedPrice()
        .map_err(err)?
        .to_string_lossy())
}

/// Opens the Store's purchase dialog. True when the add-on is now owned (bought, or already was).
pub fn purchase() -> Result<bool, String> {
    let ctx = context()?;
    let p = product(&ctx)?;
    p.RequestPurchaseAsync().map_err(err)?.join().map_err(err)?;
    owned()
}
