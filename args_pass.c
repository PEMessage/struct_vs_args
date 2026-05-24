int foo_args(int inlen, int *inptr, int outlen, int *outptr)
{
    int sum = inlen + outlen;
    if (inptr)
        sum += *inptr;
    if (outptr)
        sum += *outptr;
    return sum;
}
