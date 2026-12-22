using System.IdentityModel.Tokens.Jwt;
using System.Net;
using System.Net.Http.Headers;
using System.Security.Claims;
using System.Text;
using DateAndTime.Api.Data;
using DateAndTime.Api.Domain;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.IdentityModel.Tokens;

namespace DateAndTime.Api.Tests;

public sealed class TokenSecurityTests
{
    [Theory]
    [InlineData("wrong-issuer", "dateandtime-web", "Client", false)]
    [InlineData("dateandtime-api", "wrong-audience", "Client", false)]
    [InlineData("dateandtime-api", "dateandtime-web", null, false)]
    [InlineData("dateandtime-api", "dateandtime-web", "UnknownRole", false)]
    [InlineData("dateandtime-api", "dateandtime-web", "999", false)]
    [InlineData("dateandtime-api", "dateandtime-web", "Admin", false)]
    [InlineData("dateandtime-api", "dateandtime-web", "Manager", false)]
    [InlineData("dateandtime-api", "dateandtime-web", "Client", true)]
    public async Task SignedTokensWithInvalidClaimsOrExpiryAreRejected(string issuer, string audience, string? role, bool expired)
    {
        await using var factory = new ApiFactory();
        using var client = factory.CreateClient();
        var id = Guid.NewGuid();
        using (var scope = factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            db.Users.Add(new User { Id = id, Email = "claims@example.test", DisplayName = "Claims", PasswordHash = "unused", Role = UserRole.Client, CreatedAtUtc = DateTime.UtcNow });
            await db.SaveChangesAsync();
        }
        var claims = new List<Claim> { new(JwtRegisteredClaimNames.Sub, id.ToString()) };
        if (role is not null) claims.Add(new Claim(ClaimTypes.Role, role));
        var key = new SymmetricSecurityKey(Encoding.UTF8.GetBytes("integration-tests-only-signing-key-1234567890"));
        var token = new JwtSecurityToken(issuer, audience, claims,
            expires: DateTime.UtcNow.AddMinutes(expired ? -5 : 10),
            signingCredentials: new SigningCredentials(key, SecurityAlgorithms.HmacSha256));
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", new JwtSecurityTokenHandler().WriteToken(token));
        using var response = await client.GetAsync("/api/auth/session");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
        Assert.Contains("no-store", response.Headers.CacheControl!.ToString());
    }
}
