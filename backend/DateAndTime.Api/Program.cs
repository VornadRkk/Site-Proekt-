using System.Net;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Threading.RateLimiting;
using System.Text;
using System.Security.Claims;
using DateAndTime.Api.Data;
using DateAndTime.Api.Domain;
using DateAndTime.Api.Services;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;

using Prometheus;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddProblemDetails();
builder.Logging.ClearProviders();
builder.Logging.AddJsonConsole();
builder.Services
    .AddControllers()
    .AddJsonOptions(options =>
    {
        options.JsonSerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.CamelCase;
        options.JsonSerializerOptions.Converters.Add(new JsonStringEnumConverter(JsonNamingPolicy.CamelCase, allowIntegerValues: false));
    });

var jwtKey = builder.Configuration["Jwt:Key"] ?? throw new InvalidOperationException("Jwt:Key is not configured.");
if (Encoding.UTF8.GetByteCount(jwtKey) < 32) throw new InvalidOperationException("Jwt:Key must contain at least 32 UTF-8 bytes.");
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Events = new JwtBearerEvents { OnTokenValidated = async context => {
            var idText = context.Principal?.FindFirst(ClaimTypes.NameIdentifier)?.Value;
            var roleText = context.Principal?.FindFirst(ClaimTypes.Role)?.Value;
            if (!Guid.TryParse(idText, out var id) || !Enum.TryParse<UserRole>(roleText, out var role) || !Enum.IsDefined(role))
            {
                context.Fail("Invalid session");
                return;
            }
            var db = context.HttpContext.RequestServices.GetRequiredService<AppDbContext>();
            if (!await db.Users.AnyAsync(x => x.Id == id && x.IsActive && x.Role == role, context.HttpContext.RequestAborted)) context.Fail("Invalid session");
        }};
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuerSigningKey = true,
            IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwtKey)),
            ValidateIssuer = true,
            ValidIssuer = builder.Configuration["Jwt:Issuer"] ?? "dateandtime-api",
            ValidateAudience = true,
            ValidAudience = builder.Configuration["Jwt:Audience"] ?? "dateandtime-web",
            ValidAlgorithms = [SecurityAlgorithms.HmacSha256],
            ValidateLifetime = true,
            ClockSkew = TimeSpan.FromMinutes(1)
        };
    });
builder.Services.AddAuthorization();
builder.Services.AddSingleton<PasswordHasher>();
builder.Services.AddSingleton<JwtTokenService>();

builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    options.ForwardLimit = 1;
    options.KnownNetworks.Clear();
    options.KnownProxies.Clear();
    options.KnownProxies.Add(IPAddress.Loopback);
    options.KnownProxies.Add(IPAddress.IPv6Loopback);
});

var connectionString = builder.Configuration.GetConnectionString("MySql")
    ?? throw new InvalidOperationException("Connection string 'MySql' is not configured.");

var serverVersionText = builder.Configuration["Database:ServerVersion"] ?? "8.4.0";
var serverVersion = new MySqlServerVersion(Version.Parse(serverVersionText));

builder.Services.AddDbContext<AppDbContext>(options =>
    options.UseMySql(
        connectionString,
        serverVersion,
        mysql => mysql.EnableRetryOnFailure(5, TimeSpan.FromSeconds(5), null)));

var allowedOrigins = builder.Configuration.GetSection("Frontend:AllowedOrigins").Get<string[]>()
    ?? ["http://localhost:5173", "http://127.0.0.1:5173"];

builder.Services.AddCors(options =>
{
    options.AddPolicy("Frontend", policy =>
        policy.WithOrigins(allowedOrigins)
            .AllowAnyHeader()
            .AllowAnyMethod());
});

builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy("applications", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 10,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                QueueProcessingOrder = QueueProcessingOrder.OldestFirst
            }));
    options.AddPolicy("admin-login", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 5,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                QueueProcessingOrder = QueueProcessingOrder.OldestFirst
            }));
});

builder.Services.AddHealthChecks().AddCheck<DatabaseHealthCheck>("mysql");

var app = builder.Build();

app.UseForwardedHeaders();
app.UseHttpMetrics();
app.UseExceptionHandler();
app.Use(async (context, next) => {
    context.Response.Headers["X-Content-Type-Options"] = "nosniff";
    context.Response.Headers["Referrer-Policy"] = "strict-origin-when-cross-origin";
    if (context.Request.Path.StartsWithSegments("/api/auth") || context.Request.Headers.ContainsKey("Authorization"))
        context.Response.Headers.CacheControl = "no-store";
    if (!app.Environment.IsDevelopment() && !app.Environment.IsEnvironment("Testing") && context.Request.Path.StartsWithSegments("/api") && !context.Request.IsHttps) {
        context.Response.StatusCode = 503;
        await context.Response.WriteAsJsonAsync(new { message = "API requires HTTPS." });
        return;
    }
    await next();
    var status = context.Response.StatusCode;
    var authEvent = context.Request.Path.StartsWithSegments("/api/auth") && HttpMethods.IsPost(context.Request.Method);
    var staffWrite = (context.User.IsInRole("Admin") || context.User.IsInRole("Manager")) && !HttpMethods.IsGet(context.Request.Method) && context.Request.Path.StartsWithSegments("/api");
    if (authEvent || staffWrite || status is 401 or 403 or 429)
        app.Logger.LogInformation("SecurityEvent Method={Method} Path={Path} Status={Status} UserId={UserId} TraceId={TraceId}",
            context.Request.Method, context.Request.Path.Value, status,
            context.User.FindFirstValue(ClaimTypes.NameIdentifier) ?? "anonymous", context.TraceIdentifier);
});
app.UseCors("Frontend");
app.UseAuthentication();
app.UseAuthorization();

if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
}

app.UseRateLimiter();
app.MapControllers();
app.MapMetrics();
app.MapHealthChecks("/health");

if (!app.Environment.IsEnvironment("Testing"))
{
    await using var scope = app.Services.CreateAsyncScope();
    var dbContext = scope.ServiceProvider.GetRequiredService<AppDbContext>();
    await dbContext.Database.MigrateAsync();
    await DatabaseInitializer.InitializeAsync(dbContext, app.Configuration, scope.ServiceProvider.GetRequiredService<PasswordHasher>());
}

await app.RunAsync();

public partial class Program;
