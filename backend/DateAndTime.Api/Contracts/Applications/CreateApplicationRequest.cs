using System.ComponentModel.DataAnnotations;
using DateAndTime.Api.Domain;

namespace DateAndTime.Api.Contracts.Applications;

public sealed class CreateApplicationRequest
{
    [Required, StringLength(100, MinimumLength = 2)]
    [RegularExpression(@"^ *\p{L}[\p{L} ]*\p{L} *$", ErrorMessage = "Name must contain at least two letters and only letters and spaces.")]
    public required string ClientName { get; init; }

    [Required, StringLength(30, MinimumLength = 10)]
    [RegularExpression(@"^(?=(?:[^0-9]*[0-9]){10,15}[^0-9]*$)\+?[0-9() -]+$", ErrorMessage = "Phone must contain 10 to 15 digits.")]
    public required string Phone { get; init; }

    [Required, EmailAddress, StringLength(254)]
    [RegularExpression(@"^[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+(?:\.[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+)*@(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+(?:[A-Za-z]{2,63}|[Xx][Nn]--[A-Za-z0-9-]{1,58}[A-Za-z0-9])$", ErrorMessage = "Email must include a valid domain and top-level domain.")]
    public required string Email { get; init; }

    [Required]
    public ServiceCategory? EventType { get; init; }

    [Required]
    public DateOnly? EventDate { get; init; }

    [Range(1, 5000)]
    public int GuestCount { get; init; }

    [StringLength(2000)]
    public string? Comment { get; init; }
}
