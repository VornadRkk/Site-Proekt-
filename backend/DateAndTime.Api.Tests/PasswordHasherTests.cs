using System.Security.Cryptography;
using DateAndTime.Api.Data;
using DateAndTime.Api.Domain;
using DateAndTime.Api.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;

namespace DateAndTime.Api.Tests;

public sealed class PasswordHasherTests
{
    private const string Password = "A-long-password-123";
    private readonly PasswordHasher hasher = new();

    [Fact]
    public void SaltIsUniqueAndOnlyTheCorrectPasswordVerifies()
    {
        var first = hasher.Hash(Password);
        var second = hasher.Hash(Password);

        Assert.NotEqual(first, second);
        Assert.True(hasher.Verify(Password, first));
        Assert.True(hasher.Verify(Password, second));
        Assert.False(hasher.Verify("A-wrong-password-123", first));
    }

    [Fact]
    public void ExistingPbkdf2HashesStillVerify()
    {
        var salt = RandomNumberGenerator.GetBytes(16);
        var key = Rfc2898DeriveBytes.Pbkdf2(Password, salt, 120_000, HashAlgorithmName.SHA256, 32);
        var existing = $"pbkdf2-sha256$120000${Convert.ToBase64String(salt)}${Convert.ToBase64String(key)}";

        Assert.True(hasher.Verify(Password, existing));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("not-a-hash")]
    [InlineData("other$120000$AA==$AA==")]
    [InlineData("pbkdf2-sha256$invalid$AA==$AA==")]
    [InlineData("pbkdf2-sha256$0$AA==$AA==")]
    [InlineData("pbkdf2-sha256$-1$AA==$AA==")]
    [InlineData("pbkdf2-sha256$2147483647$AA==$AA==")]
    [InlineData("pbkdf2-sha256$120000$invalid-base64$AA==")]
    [InlineData("pbkdf2-sha256$120000$AA==$invalid-base64")]
    [InlineData("pbkdf2-sha256$120000$AA==$AA==")]
    [InlineData("pbkdf2-sha256$120000$$")]
    public void UnknownUsersAndMalformedHashesFailClosed(string? encoded)
    {
        Assert.False(hasher.Verify(Password, encoded));
    }

    [Fact]
    public void OversizedValuesAreRejected()
    {
        Assert.False(hasher.Verify(Password, new string('x', 301)));
        Assert.False(hasher.Verify(new string('x', 129), hasher.Hash(Password)));
        Assert.Throws<ArgumentException>(() => hasher.Hash(new string('x', 129)));
    }

    [Theory]
    [InlineData("")]
    [InlineData("short")]
    [InlineData("           ")]
    [InlineData("12345678901")]
    public async Task InitialAdministratorRejectsWeakPasswords(string password)
    {
        await using var db = CreateEmptyDatabase();
        var configuration = Configuration(password);

        await Assert.ThrowsAsync<InvalidOperationException>(() => DatabaseInitializer.InitializeAsync(db, configuration, hasher));
        Assert.Empty(db.Users);
    }

    [Fact]
    public async Task InitialAdministratorRejectsOversizedPassword()
    {
        await using var db = CreateEmptyDatabase();

        await Assert.ThrowsAsync<InvalidOperationException>(() => DatabaseInitializer.InitializeAsync(db, Configuration(new string('x', 129)), hasher));
        Assert.Empty(db.Users);
    }

    [Fact]
    public async Task BootstrapCreatesHashedAdministratorAndDoesNotResetExistingPassword()
    {
        await using var db = CreateEmptyDatabase();
        await DatabaseInitializer.InitializeAsync(db, Configuration(Password), hasher);
        var admin = await db.Users.SingleAsync();

        Assert.Equal(UserRole.Admin, admin.Role);
        Assert.True(hasher.Verify(Password, admin.PasswordHash));
        Assert.NotEqual(Password, admin.PasswordHash);

        await DatabaseInitializer.InitializeAsync(db, Configuration("A-different-password-123"), hasher);
        Assert.True(hasher.Verify(Password, (await db.Users.SingleAsync()).PasswordHash));
    }

    private static AppDbContext CreateEmptyDatabase() => new(new DbContextOptionsBuilder<AppDbContext>()
        .UseInMemoryDatabase(Guid.NewGuid().ToString()).Options);

    private static IConfiguration Configuration(string password) => new ConfigurationBuilder()
        .AddInMemoryCollection(new Dictionary<string, string?> { ["Admin:Password"] = password }).Build();
}
