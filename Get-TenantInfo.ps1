#!/usr/bin/env pwsh
#Requires -Version 7.0

<#
.SYNOPSIS
    Find the home Entra ID (Azure AD) tenant for an email address or domain.

.DESCRIPTION
    Queries only unauthenticated, public Microsoft endpoints:

      * OpenID discovery  https://<loginHost>/<domain>/.well-known/openid-configuration
            -> tenant id, tenant region, cloud instance
      * GetUserRealm      https://<loginHost>/GetUserRealm.srf?login=<login>&json=1
            -> namespace type (Managed / Federated), tenant brand, federation + ADFS endpoints
      * userrealm v2.1    https://<loginHost>/common/userrealm/<login>?api-version=2.1
            -> sign-in branding assets, when the tenant publishes any

    No account, token or module is required. This is the local replacement for the
    retired anonymous AADInternals OSINT page.

    Known limitation: the default <name>.onmicrosoft.com domain and the verified-domain
    list are no longer returned by Microsoft's public endpoints (the autodiscover
    GetFederationInformation response stopped carrying MOERA domains), so this tool
    reports what is still public instead of guessing.

.PARAMETER Email
    User email address. The domain part determines the tenant.

.PARAMETER Domain
    Domain name, when you have no email address.

.PARAMETER Environment
    Commercial (default) or GCC (login.microsoftonline.us).

.PARAMETER Json
    Emit a JSON object instead of a formatted list.

.EXAMPLE
    ./Get-TenantInfo.ps1 -Email steve@megabigtech.com

.EXAMPLE
    ./Get-TenantInfo.ps1 -Domain megabigtech.com -Json

.OUTPUTS
    Exit code 0 when a tenant was resolved, 1 when the domain is not a verified
    Entra ID domain.
#>

[CmdletBinding(DefaultParameterSetName = 'Email')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Email', Position = 0)]
    [ValidatePattern('^[^@\s]+@[^@\s]+\.[^@\s]+$')]
    [string]$Email,

    [Parameter(Mandatory, ParameterSetName = 'Domain')]
    [ValidatePattern('^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$')]
    [string]$Domain,

    [ValidateSet('Commercial', 'GCC')]
    [string]$Environment = 'Commercial',

    [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Consumer (personal Microsoft account) tenant and the domains that resolve to it.
$consumerTenantId = 'f8cdef31-a31e-4b4a-93e4-5f571e91255a'
$consumerDomains  = @(
    'outlook.com', 'hotmail.com', 'live.com', 'msn.com', 'passport.com',
    'outlook.co.uk', 'hotmail.co.uk', 'live.co.uk', 'outlook.fr', 'hotmail.fr',
    'outlook.de', 'hotmail.de', 'live.de', 'outlook.jp', 'hotmail.jp', 'live.jp'
)

$loginHost = if ($Environment -eq 'GCC') { 'login.microsoftonline.us' } else { 'login.microsoftonline.com' }

$login = $null
if ($PSCmdlet.ParameterSetName -eq 'Email') {
    $Domain = ($Email -split '@')[-1]
    $login  = $Email
}
$Domain = $Domain.ToLowerInvariant()
if (-not $login) { $login = "user@$Domain" }

function Invoke-PublicJson {
    param([Parameter(Mandatory)][string]$Uri)

    try {
        Invoke-RestMethod -Uri $Uri -TimeoutSec 20 -ErrorAction Stop
    }
    catch {
        Write-Verbose "GET $Uri failed: $($_.Exception.Message)"
        return $null
    }
}

function Get-Prop {
    param($InputObject, [Parameter(Mandatory)][string]$Name)

    if ($null -ne $InputObject -and $InputObject.PSObject.Properties.Name -contains $Name) {
        return $InputObject.$Name
    }
    return $null
}

# --- 1. tenant id, region, cloud instance --------------------------------------
$oidc = Invoke-PublicJson "https://$loginHost/$Domain/.well-known/openid-configuration"
if (-not $oidc) {
    Write-Error "'$Domain' is not a verified Entra ID domain (no OpenID configuration returned)."
    exit 1
}

$issuer = [string](Get-Prop $oidc 'issuer')
$tenantId = $null
if ($issuer -match '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}') {
    $tenantId = $Matches[0].ToLowerInvariant()
}
if (-not $tenantId) {
    Write-Error "Could not read a tenant id from the issuer '$issuer'."
    exit 1
}

$tenantRegion  = Get-Prop $oidc 'tenant_region_scope'
$cloudInstance = Get-Prop $oidc 'cloud_instance_name'

# --- 2. namespace type, brand, federation -------------------------------------
$encodedLogin = [uri]::EscapeDataString($login)
$realm = Invoke-PublicJson "https://$loginHost/GetUserRealm.srf?login=$encodedLogin&json=1"

$namespaceType = Get-Prop $realm 'NameSpaceType'
$tenantBrand   = Get-Prop $realm 'FederationBrandName'
# Federated domains expose their ADFS / IdP passive-auth endpoint as AuthURL.
$adfsAuthUrl   = Get-Prop $realm 'AuthURL'

# --- 3. branding assets (optional) --------------------------------------------
$realm21 = Invoke-PublicJson "https://$loginHost/common/userrealm/${encodedLogin}?api-version=2.1"
$bannerLogo = $null
$branding = Get-Prop $realm21 'TenantBrandingInfo'
if ($branding -and $branding.Count -gt 0) {
    $bannerLogo = Get-Prop $branding[0] 'BannerLogo'
}

# The protocol only shows up in the v2.1 payload (lowercase key); AuthURL is a fallback source.
$federationProto = Get-Prop $realm21 'federation_protocol'
if (-not $federationProto) { $federationProto = Get-Prop $realm 'FederationProtocol' }
if (-not $adfsAuthUrl) { $adfsAuthUrl = Get-Prop $realm21 'AuthURL' }

$isConsumer = ($tenantId -eq $consumerTenantId) -or ($consumerDomains -contains $Domain)
$ssoEnabled = ($namespaceType -eq 'Federated')

$result = [pscustomobject]@{
    Email                    = if ($PSCmdlet.ParameterSetName -eq 'Email') { $Email } else { $null }
    Domain                   = $Domain
    TenantId                 = $tenantId
    TenantRegion             = $tenantRegion
    CloudInstance            = $cloudInstance
    TenantBrand              = $tenantBrand
    NamespaceType            = $namespaceType
    SsoEnabled               = $ssoEnabled
    FederationProtocol       = $federationProto
    AdfsAuthUrl              = $adfsAuthUrl
    BrandingBannerLogo       = $bannerLogo
    ConsumerTenant           = $isConsumer
    ConnectCommand           = "Connect-AzAccount -TenantId $tenantId"
    NotAvailable             = 'Default .onmicrosoft.com domain and verified-domain list are no longer exposed by public endpoints'
}

if ($Json) {
    $result | ConvertTo-Json -Depth 4
    if ($isConsumer) {
        Write-Warning "'$Domain' resolves to the consumer (personal Microsoft account) tenant - there is no organisation tenant."
    }
    exit 0
}

$result | Format-List Email, Domain, TenantId, TenantRegion, CloudInstance, TenantBrand,
                       NamespaceType, SsoEnabled, FederationProtocol, AdfsAuthUrl,
                       BrandingBannerLogo, ConsumerTenant

if ($isConsumer) {
    Write-Warning "'$Domain' resolves to the consumer (personal Microsoft account) tenant - there is no organisation tenant."
}
else {
    Write-Host "Sign in to this tenant:  Connect-AzAccount -TenantId $tenantId"
}
exit 0
