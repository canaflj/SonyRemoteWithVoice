import '../../domain/tv_exception.dart';
import '../platform/secure_transport.dart';

TvException tvExceptionFromTransport(TransportException e) => TvException(switch (e.error) {
  TransportError.unreachable => TvErrorKind.unreachable,
  TransportError.timeout => TvErrorKind.timeout,
  TransportError.tlsRejected => TvErrorKind.notPaired,
  TransportError.certificateMismatch => TvErrorKind.identityMismatch,
  TransportError.closed || TransportError.io => TvErrorKind.unreachable,
}, e.detail);
