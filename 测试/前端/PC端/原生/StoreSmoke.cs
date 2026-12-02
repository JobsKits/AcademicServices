using System.Text.Json.Nodes;
using System.Security.Cryptography.X509Certificates;
using Zhixu;
using static Zhixu.ShopStore;

void Check(bool value,string label) { if(!value)throw new Exception(label); }
string preferences=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Jobs","ZhixuNative","preferences.json");
byte[]? originalPreferences=File.Exists(preferences)?File.ReadAllBytes(preferences):null;
try {
using var root=X509CertificateLoader.LoadCertificateFromFile(args[1]);
var chainPolicy=new X509ChainPolicy
{
    TrustMode=X509ChainTrustMode.CustomRootTrust,
    RevocationMode=X509RevocationMode.NoCheck,
};
chainPolicy.CustomTrustStore.Add(root);
using var handler=new SocketsHttpHandler { AllowAutoRedirect=false };
handler.SslOptions.CertificateChainPolicy=chainPolicy;
var store=new ShopStore(handler) { Api=args[0], Timeout=1500 };
await store.Refresh();Check(store.Online&&store.Products.Count>0,"live products");
await store.Login(new(){["account"]="customer",["password"]="demo-customer"});
var product=store.Products[0]!;
await store.Write("/shop-orders",new(){["product_id"]=S(product,"id"),["product_version"]=N(product,"version"),["requirements"]="C# native fixture",["contact"]="fixture",["delivery_requirements"]="fixture"});
var order=store.Orders[0]!;
Check(!S(order,"id").StartsWith("demo-"),"real order identity");
await store.Write("/shop-orders/"+S(order,"id")+"/actions",new(){["action"]="pay",["expected_version"]=N(order,"version"),["channel"]="wechat"});
order=store.Orders[0]!;Check(S(order,"status")=="pending_completion","mock payment");
string uid=S(store.User,"id");
string email="  任意邮箱 / unverified  ",phone="  +86 任意号码  ",mood="  慢慢来，每一步都算数。  ";
await store.SaveProfile(new(){["username"]="customer",["email"]=email,["phone"]=phone,["mood"]=mood});
Check(S(store.User,"id")==uid&&S(store.User,"email")==email&&S(store.User,"phone")==phone&&S(store.User,"mood")==mood,"live profile preserves UID and verbatim contacts");
await store.SaveProfile(new(){["mood"]="只更新心情"});
Check(S(store.User,"username")=="customer"&&S(store.User,"email")==email&&S(store.User,"phone")==phone&&S(store.User,"mood")=="只更新心情","partial mood retains profile fields");
try { await store.SaveProfile(new(){["id"]="client-uid"});throw new Exception("client changed UID"); }
catch(ApiException error)when(error.Status==422) { Check(S(store.User,"id")==uid,"rejected UID edit preserves local identity"); }
await store.SaveProfile(new(){["email"]="",["phone"]=""});
Check(S(store.User,"email")==""&&S(store.User,"phone")==""&&S(store.User,"id")==uid,"explicit contact clears");
var policy = await store.AuthenticationPolicy();
Check(policy.EmailVerificationRequired && policy.PasswordMinimum == 8 && !policy.AcceptsPassword("abcd"), "verification defaults on and Demo retains eight characters");
string identity=Guid.NewGuid().ToString("N")[..12];
string usernameOnly="win_noemail_"+identity;
await store.Authentication("/auth/register",new(){["username"]=usernameOnly,["password"]="FixturePassword1!",["confirm_password"]="FixturePassword1!"});
await store.Login(new(){["account"]=usernameOnly,["password"]="FixturePassword1!"});
Check(store.LiveSession&&S(store.User,"username")==usernameOnly&&S(store.User,"email")=="","live username-only registration");
string verifiedEmail="win-"+identity+"@example.test";
string verifiedUsername="win_"+identity;
var emailCode=await store.Authentication("/auth/email-code",new(){["email"]=verifiedEmail,["purpose"]="register"});
await store.Authentication("/auth/register",new(){["username"]=verifiedUsername,["email"]=verifiedEmail,["code"]=S(emailCode,"demo_code"),["password"]="FixturePassword1!",["confirm_password"]="FixturePassword1!"});
await store.Login(new(){["account"]=verifiedEmail,["password"]="FixturePassword1!"});
Check(store.LiveSession&&S(store.User,"username")==verifiedUsername,"live verified-email registration");
try { await store.Login(new(){["account"]="customer",["password"]="wrong-password"});throw new Exception("401 demo bypass"); }
catch(ApiException error)when(error.Status==401) { Check(store.User==null,"401 session cleared"); }
store.Save(store.Language,store.Theme,"https://127.0.0.1:1/api/v1",1500);
await store.Login(new(){["account"]="customer",["password"]="demo-customer"});
string demoUID=S(store.User,"id");
await store.SaveProfile(new(){["email"]=email,["phone"]=phone,["mood"]=mood});
Check(!store.LiveSession&&S(store.User,"id")==demoUID&&S(store.User,"email")==email&&S(store.User,"phone")==phone&&S(store.User,"mood")==mood,"offline profile saves locally without altering UID");
await store.SaveProfile(new(){["mood"]="离线局部心情"});
Check(S(store.User,"email")==email&&S(store.User,"phone")==phone&&S(store.User,"mood")=="离线局部心情","offline partial mood retains contacts");
await store.Write("/shop-orders",new(){["product_id"]=S(store.Products[0],"id"),["product_version"]=N(store.Products[0],"version")});
Check(S(store.Orders[0],"id").StartsWith("demo-")&&!store.Online,"offline identity isolation");
store.Logout();
await store.Login(new(){["account"]="customer2",["password"]="demo-customer"});
Check(S(store.User,"id")!=demoUID&&S(store.User,"email")!=email&&S(store.User,"phone")!=phone&&S(store.User,"mood")!="离线局部心情"&&store.Orders.Count==0,"offline second user has no first-user profile or orders");
await store.SaveProfile(new(){["email"]="second-user-contact",["phone"]="second-user-phone",["mood"]="第二位用户"});
Check(S(store.User,"id")=="demo-customer2"&&S(store.User,"email")=="second-user-contact","second demo identity remains isolated");
foreach(var username in new[]{"win_local_noemail_one","win_local_noemail_two"})
{
    await store.Authentication("/auth/register",new(){["username"]=username,["password"]="LocalPassword1!",["confirm_password"]="LocalPassword1!"});
    await store.Login(new(){["account"]=username,["password"]="LocalPassword1!"});
    Check(!store.LiveSession&&S(store.User,"username")==username&&S(store.User,"email")=="","offline username-only registration");
}
const string offlineEmail="win-local@example.test";
var offlineCode=await store.Authentication("/auth/email-code",new(){["email"]=offlineEmail,["purpose"]="register"});
await store.Authentication("/auth/register",new(){["username"]="win_local_verified",["email"]=offlineEmail,["code"]=S(offlineCode,"demo_code"),["password"]="LocalPassword1!",["confirm_password"]="LocalPassword1!"});
await store.Login(new(){["account"]=offlineEmail,["password"]="LocalPassword1!"});
Check(!store.LiveSession&&S(store.User,"username")=="win_local_verified","offline verified-email registration");
using var mailFixture = new MailFixture();
var mailStore = new ShopStore(mailFixture) { Api = "https://127.0.0.1:8080/api/v1", Timeout = 100 };
await mailStore.CheckDemoMode();
Check(mailStore.DemoAvailable,"SMTP test enables local demo");
try
{
    await mailStore.Request("/auth/config");
    throw new Exception("normal request bypassed short timeout");
}
catch(ApiException error) when(error.TransportOffline) {}
try
{
    await mailStore.Authentication("/auth/email-code",new(){["email"]="mail-failure@example.test",["purpose"]="register"});
    throw new Exception("SMTP failure generated an offline demo code");
}
catch(ApiException error) when(error.Status==503&&error.Message=="email_unavailable") {}
mailStore.Timeout = 1500;
var debugPolicy = await mailStore.AuthenticationPolicy();
Check(!debugPolicy.EmailVerificationRequired && debugPolicy.PasswordMinimum == 4, "explicit debug policy from auth config");
Check(debugPolicy.AcceptsPassword("字😊ab") && !debugPolicy.AcceptsPassword("😊ab"), "debug password counts Unicode scalars");
Console.WriteLine("PASS C# native store: live buy/payment/SaveProfile, verbatim contacts and clears, read-only UID, partial mood, 401 rejection, isolated offline profiles/orders, live/offline username-only and verified-email registrations, SMTP timeout and error passthrough");
} finally {
    if(originalPreferences is null)File.Delete(preferences);
    else File.WriteAllBytes(preferences,originalPreferences);
}

sealed class MailFixture : HttpMessageHandler
{
    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        if(request.RequestUri!.AbsolutePath.EndsWith("/shop-config", StringComparison.Ordinal))
        {
            return new(System.Net.HttpStatusCode.OK) { Content = new StringContent("{\"demo_mode\":true}") };
        }
        await Task.Delay(350, cancellationToken);
        if (request.RequestUri.AbsolutePath.EndsWith("/auth/config", StringComparison.Ordinal))
        {
            return new(System.Net.HttpStatusCode.OK) { Content = new StringContent("{\"registration_email_verification_required\":false,\"debug_mode\":true}") };
        }
        return new(System.Net.HttpStatusCode.ServiceUnavailable) { Content = new StringContent("{\"message\":\"email_unavailable\"}") };
    }
}
