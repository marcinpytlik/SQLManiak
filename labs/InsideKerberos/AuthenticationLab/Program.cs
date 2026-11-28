using System.Data;
using System.Diagnostics;
using System.Security.Principal;
using Microsoft.AspNetCore.Authentication.Negotiate;
using Microsoft.Data.SqlClient;

var builder = WebApplication.CreateBuilder(args);
var domainMode = builder.Configuration.GetValue<bool>("Lab:DomainMode");
if (domainMode && !OperatingSystem.IsWindows())
    throw new PlatformNotSupportedException("Domain mode requires Windows.");
if (domainMode)
{
    builder.Services.AddAuthentication(NegotiateDefaults.AuthenticationScheme).AddNegotiate();
    builder.Services.AddAuthorization();
}
var app = builder.Build();
// This lab is loopback-only by default. Never expose local mode to a network.
if (domainMode)
{
    app.UseAuthentication();
    app.UseAuthorization();
}
app.Use(async (ctx, next) =>
{
    if (domainMode && !ctx.Request.IsHttps)
    {
        ctx.Response.StatusCode = 403;
        return;
    }
    if (!domainMode && (ctx.Connection.RemoteIpAddress is not { } address ||
        !System.Net.IPAddress.IsLoopback(address)))
    {
        ctx.Response.StatusCode = 403;
        return;
    }
    ctx.Response.Headers["Cache-Control"] = "no-store";
    await next();
});

var home = app.MapGet("/", () => Results.Content("""
<!doctype html><html lang="en"><meta charset="utf-8"><title>Inside Kerberos #10</title>
<h1>Authentication Lab</h1>
<p>Choose a fixed server-side connection profile. No passwords or tokens are returned.</p>
<label>Mode <select id="mode"><option>sql</option><option>service</option><option>delegate</option></select></label>
<label>Pooling <input id="pool" type="checkbox" checked></label>
<button id="run">Run three probes</button><pre id="result"></pre>
<script>
document.getElementById('run').onclick=async()=>{
 const out=document.getElementById('result');out.textContent='Running...';
 try {const r=await fetch('/probe/'+document.getElementById('mode').value+'?pooling='+document.getElementById('pool').checked);
 out.textContent=JSON.stringify(await r.json(),null,2);}
 catch {out.textContent='Request failed';}
};
</script></html>
""", "text/html"));
var probe = app.MapGet("/probe/{mode}", async (string mode, bool? pooling, HttpContext ctx, CancellationToken ct) =>
{
    if (mode is not ("sql" or "service" or "delegate"))
        return Results.BadRequest(new { error = "Unknown mode." });
    if (!domainMode && mode != "sql")
        return Results.BadRequest(new { error = "Windows profiles require domain mode." });
    var raw = app.Configuration.GetConnectionString(mode == "sql" ? "Sql" : "Windows");
    if (string.IsNullOrWhiteSpace(raw))
        return Results.BadRequest(new { error = "Connection profile not configured." });
    var requestIdentity = ctx.User.Identity?.IsAuthenticated == true ? ctx.User.Identity.Name : null;
    string? processIdentity = null;
    if (OperatingSystem.IsWindows())
    {
        using var current = WindowsIdentity.GetCurrent();
        processIdentity = current.Name;
    }
    try
    {
        var cs = new SqlConnectionStringBuilder(raw)
        {
            Pooling = pooling ?? true,
            ApplicationName = "InsideKerberos10-" + mode,
            ConnectTimeout = 5,
            InitialCatalog = "KerberosAuthLab10"
        };
        if (cs.TrustServerCertificate || cs.Encrypt == SqlConnectionEncryptOption.Optional ||
            cs.IntegratedSecurity != (mode != "sql") ||
            cs.Authentication != SqlAuthenticationMethod.NotSpecified)
            return Results.BadRequest(new { error = "Authentication profile mismatch." });
        async Task<object> Execute()
        {
            var samples = new List<object>();
            string? executionIdentity = null;
            string? impersonationLevel = null;
            if (OperatingSystem.IsWindows())
            {
                using var effective = WindowsIdentity.GetCurrent();
                executionIdentity = effective.Name;
                impersonationLevel = effective.ImpersonationLevel.ToString();
            }
            for (int i = 0; i < 3; i++)
            {
                var timer = Stopwatch.StartNew();
                await using var connection = new SqlConnection(cs.ConnectionString);
                await connection.OpenAsync(ct);
                var openMs = timer.Elapsed.TotalMilliseconds;
                await using var set = connection.CreateCommand();
                set.CommandText = "EXEC sys.sp_set_session_context @key=N'BusinessUser', @value=@user;";
                set.Parameters.Add("@user", SqlDbType.NVarChar, 256).Value =
                    (object?)requestIdentity ?? DBNull.Value;
                await set.ExecuteNonQueryAsync(ct);
                await using var cmd = connection.CreateCommand();
                cmd.CommandText = """
                    SELECT @@SPID AS SessionId, ORIGINAL_LOGIN() AS OriginalLogin,
                        SUSER_SNAME() AS SecurityContext,
                        CONNECTIONPROPERTY('auth_scheme') AS AuthScheme,
                        CONNECTIONPROPERTY('net_transport') AS Transport,
                        CONNECTIONPROPERTY('local_tcp_port') AS LocalPort,
                        CONVERT(nvarchar(256), SESSION_CONTEXT(N'BusinessUser')) AS BusinessUser,
                        (SELECT COUNT_BIG(*) FROM dbo.Probe) AS ProbeRows,
                        HAS_PERMS_BY_NAME(N'dbo.Probe', N'OBJECT', N'INSERT') AS CanInsert;
                    """;
                await using var reader = await cmd.ExecuteReaderAsync(ct);
                await reader.ReadAsync(ct);
                var values = new Dictionary<string, object?>();
                for (int j = 0; j < reader.FieldCount; j++)
                    values[reader.GetName(j)] = reader.IsDBNull(j) ? null : reader.GetValue(j);
                samples.Add(new { iteration = i + 1, openMs, connection.ClientConnectionId, values });
            }
            return new { mode, pooling = cs.Pooling, requestIdentity, processIdentity,
                executionIdentity, impersonationLevel, samples };
        }
        object report;
        if (mode == "delegate")
        {
            if (!OperatingSystem.IsWindows() ||
                ctx.User.Identity is not WindowsIdentity identity || !identity.IsAuthenticated)
                return Results.BadRequest(new { error = "Authenticated Windows token required." });
            report = await WindowsIdentity.RunImpersonatedAsync(identity.AccessToken, Execute);
        }
        else report = await Execute();
        return Results.Ok(report);
    }
    catch (SqlException ex)
    {
        // Do not return or log connection strings, tickets, tokens or exception messages.
        return Results.Json(new { error = "SQL probe failed", number = ex.Number, state = ex.State }, statusCode: 502);
    }
    catch (Exception ex) when (ex is InvalidOperationException or ArgumentException or System.Security.SecurityException)
    {
        return Results.Json(new { error = "Configuration or Windows context failed." }, statusCode: 500);
    }
});
if (domainMode) { home.RequireAuthorization(); probe.RequireAuthorization(); }
app.Run();
