use strict;
use warnings;
use Test::More;
use HTTP::Request  ();
use HTTP::Response ();

{

    package Test::QueryRedirectUA;
    use parent 'LWP::UserAgent';

    sub simple_request {
        my ($self, $request) = @_;
        push @{$self->{captured_requests}}, $request->clone;
        my $response = HTTP::Response->new(
            @{$self->{captured_requests}} == 1 ? $self->{redirect_code} : 200);
        $response->header(Location => '/new')
            if @{$self->{captured_requests}} == 1;
        $response->request($request);
        return $response;
    }
}

sub redirect_case {
    my ($method, $code, $allowed, $expected_method) = @_;
    my %opts;
    $opts{requests_redirectable} = $allowed if defined $allowed;
    my $ua = Test::QueryRedirectUA->new(%opts);
    $ua->{redirect_code}     = $code;
    $ua->{captured_requests} = [];

    my $request  = HTTP::Request->new($method => 'http://example.test/old');
    my $has_body = $method ne 'GET' && $method ne 'HEAD';
    if ($has_body) {
        $request->content('x=10');
        $request->header('Content-Type' => 'application/x-www-form-urlencoded');
        $request->header('Content-Length' => 4);
    }

    my $response = $ua->request($request);
    my @captured = @{$ua->{captured_requests}};
    my $label = "$method $code" . (defined($allowed) ? ' opt-in' : ' default');
    if (!defined $expected_method) {
        is($response->code,  $code, "$label: original response");
        is(scalar @captured, 1,     "$label: no automatic redirect");
        return;
    }

    is($response->code,  200, "$label: followed redirect");
    is(scalar @captured, 2,   "$label: exactly two requests");
    my $followup = $captured[1];
    ok($followup, "$label: follow-up captured") or return;
    is($followup->method, $expected_method,          "$label: method");
    is($followup->uri,    'http://example.test/new', "$label: target");
    my $retains_body = $has_body && $expected_method eq $method;
    is($followup->content, $retains_body ? 'x=10' : '', "$label: body");
    is(
        $followup->header('Content-Type'),
        $retains_body ? 'application/x-www-form-urlencoded' : undef,
        "$label: content type"
    );
    is(
        $followup->header('Content-Length'),
        $retains_body ? 4 : undef,
        "$label: content length"
    );
    is($request->method, $method, "$label: original method unchanged");
    is(
        $request->content,
        $has_body ? 'x=10' : '',
        "$label: original body unchanged"
    );
}

for my $code (301, 302, 303, 307, 308) {
    redirect_case('QUERY', $code, ['QUERY'], $code == 303 ? 'GET' : 'QUERY');
    redirect_case('QUERY', $code, undef,     undef);
    redirect_case('POST', $code, ['POST'],
        $code == 302 || $code == 303 ? 'GET' : 'POST');

    # Method tokens are case-sensitive. Do not change extension methods.
    for my $method ('query', 'Query') {
        redirect_case($method, $code, [$method],
            $code == 302 || $code == 303 ? 'GET' : $method);
    }
    redirect_case('GET',  $code, undef, 'GET');
    redirect_case('HEAD', $code, undef, 'HEAD');
}
done_testing();
