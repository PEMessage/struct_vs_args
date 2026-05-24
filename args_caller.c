extern int foo_args(int inlen, int *inptr, int outlen, int *outptr);

int caller_args(int a, int *b, int c, int *d)
{
    return foo_args(a, b, c, d);
}
