struct packet {
    int inlen;
    int *inptr;
    int outlen;
    int *outptr;
};

int foo_struct(struct packet p)
{
    int sum = p.inlen + p.outlen;
    if (p.inptr)
        sum += *p.inptr;
    if (p.outptr)
        sum += *p.outptr;
    return sum;
}
