# Get-TenantInfo

Find the home Entra ID (Azure AD) tenant for an email address or domain — using only
**unauthenticated, public Microsoft endpoints**. No account, no token, no module.

This is a local replacement for the retired anonymous AADInternals OSINT page: you give it
an email, it tells you which tenant owns that domain, plus the tenant's region, brand,
federation state and ADFS endpoint.

## Requirements

- PowerShell 7.0 or later (Linux, macOS or Windows)
- Outbound HTTPS to `login.microsoftonline.com`
- Nothing else — no modules, no sign-in, no API keys

## Usage

```powershell
./Get-TenantInfo.ps1 -Email steve@megabigtech.com
./Get-TenantInfo.ps1 -Domain megabigtech.com
./Get-TenantInfo.ps1 -Domain megabigtech.com -Json
./Get-TenantInfo.ps1 -Email steve@megabigtech.com -Environment GCC
```

If the script is not executable, run it through the interpreter instead:

```powershell
pwsh ./Get-TenantInfo.ps1 -Email steve@megabigtech.com
```

### Example output

```
Email                 : steve@megabigtech.com
Domain                : megabigtech.com
TenantId              : 2590ccef-687d-493b-ae8d-441cbab63a72
TenantRegion          : EU
CloudInstance         : microsoftonline.com
TenantBrand           : Default Directory
NamespaceType         : Managed
SsoEnabled            : False
FederationProtocol    :
AdfsAuthUrl           :
BrandingBannerLogo    : https://aadcdn.msauthimages.net/.../bannerlogo?ts=...
ConsumerTenant        : False

Sign in to this tenant:  Connect-AzAccount -TenantId 2590ccef-687d-493b-ae8d-441cbab63a72
```

## Fields

| Field | Meaning |
|---|---|
| `TenantId` | GUID of the tenant that owns the domain |
| `TenantRegion` | Tenant region scope from OpenID discovery (e.g. `EU`, `WW`) |
| `CloudInstance` | Cloud instance name (e.g. `microsoftonline.com`) |
| `TenantBrand` | Sign-in brand name shown to users |
| `NamespaceType` | `Managed` or `Federated` |
| `SsoEnabled` | `True` when the domain is federated |
| `FederationProtocol` | e.g. `WSTrust`, when published |
| `AdfsAuthUrl` | ADFS / IdP passive-auth endpoint for federated domains |
| `BrandingBannerLogo` | Published sign-in banner asset, if any |
| `ConsumerTenant` | `True` for personal Microsoft account domains (outlook.com, hotmail.com, …) |
| `ConnectCommand` | Ready-to-paste `Connect-AzAccount` line |

Exit code `0` when a tenant was resolved, `1` when the domain is not a verified Entra ID domain
or the input fails validation.

## How it works

| Step | Endpoint | Gives |
|---|---|---|
| 1 | `https://login.microsoftonline.com/<domain>/.well-known/openid-configuration` | tenant id, region, cloud instance |
| 2 | `https://login.microsoftonline.com/GetUserRealm.srf?login=<login>&json=1` | namespace type, brand, ADFS `AuthURL` |
| 3 | `https://login.microsoftonline.com/common/userrealm/<login>?api-version=2.1` | federation protocol, branding assets |

All three are public and unauthenticated. `-Environment GCC` switches the host to
`login.microsoftonline.us`.

## Limitations

- **No default `<name>.onmicrosoft.com` domain, no verified-domain list.** Microsoft no longer
  returns MOERA domains from public endpoints, so the tool reports what is still public instead
  of guessing. The `NotAvailable` field records this.
- **No account-existence checks.** The tool resolves tenants, not individual accounts; it never
  asks whether a mailbox exists.
- **Guest users.** The tenant returned is the one that owns the email's domain. A B2B guest may
  also exist in other tenants, which cannot be determined without authentication.

## Responsible use

These endpoints are unauthenticated but not free of consequences: the anonymous OSINT service
they were built on was retired after automated request floods. Use this for authorised
assessment and lab work, keep query volume low, and treat tenant attribution as evidence of
infrastructure, not of who operated it.

## License

MIT — see [LICENSE](LICENSE).